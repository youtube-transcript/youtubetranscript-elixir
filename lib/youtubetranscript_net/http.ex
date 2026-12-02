defmodule YouTubeTranscriptNet.HTTP do
  @moduledoc false
  # Builds requests, maps failures onto Error and applies the retry rules.

  alias YouTubeTranscriptNet.{Client, Error}

  @max_retry_after 60

  @doc false
  def max_retry_after, do: @max_retry_after

  # Sends a request and returns {:ok, response} for a 2xx answer. `:retry` says whether the
  # call may be repeated automatically (GET, DELETE and POST /v1/transcript with an
  # Idempotency-Key); only retryable errors are retried, at most `max_retries` times.
  @spec request(Client.t(), atom(), String.t(), keyword()) ::
          {:ok, YouTubeTranscriptNet.Transport.response()} | {:error, Error.t()}
  def request(%Client{} = client, method, path, opts \\ []) do
    url = build_url(client.base_url <> path, Keyword.get(opts, :query, []))
    payload = if body = opts[:body], do: JSON.encode!(body)
    headers = default_headers(client, payload) ++ Keyword.get(opts, :headers, [])
    attempt(client, method, url, headers, payload, Keyword.get(opts, :retry, false), 0)
  end

  # Same as request/4, then decodes the JSON body (string keys).
  @spec json(Client.t(), atom(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def json(client, method, path, opts \\ []) do
    with {:ok, response} <- request(client, method, path, opts) do
      if String.trim(response.body) == "" do
        {:ok, %{}}
      else
        case JSON.decode(response.body) do
          {:ok, decoded} ->
            {:ok, decoded}

          {:error, _} ->
            {:error,
             Error.new("The server answered with invalid JSON.", "INVALID_RESPONSE",
               status: response.status,
               request_id: response.headers["x-request-id"]
             )}
        end
      end
    end
  end

  @doc false
  def path_segment(value), do: URI.encode(to_string(value), &URI.char_unreserved?/1)

  @doc false
  def retry_wait_ms(%Error{retry_after: retry_after}),
    do: round(min(retry_after || 0, @max_retry_after) * 1000)

  @doc false
  def now_ms, do: System.monotonic_time(:millisecond)

  defp attempt(client, method, url, headers, payload, retry?, n) do
    case send_once(client, method, url, headers, payload) do
      {:ok, response} ->
        {:ok, response}

      {:error, error} ->
        if retry? and error.retryable and n < client.max_retries do
          client.sleep.(backoff_ms(error, n))
          attempt(client, method, url, headers, payload, retry?, n + 1)
        else
          {:error, error}
        end
    end
  end

  defp send_once(client, method, url, headers, payload) do
    case client.transport.(method, url, headers, payload, client.timeout) do
      {:ok, %{status: status} = response} when status in 200..299 ->
        {:ok, response}

      {:ok, response} ->
        {:error, error_from(response)}

      {:error, :timeout} ->
        {:error, Error.new("The request timed out after #{client.timeout} ms.", "TIMEOUT")}

      {:error, reason} ->
        {:error, Error.new("Network error: #{inspect(reason)}", "NETWORK_ERROR")}
    end
  end

  defp error_from(response) do
    fields = [
      status: response.status,
      request_id: response.headers["x-request-id"],
      retry_after: parse_retry_after(response.headers["retry-after"])
    ]

    case JSON.decode(response.body || "") do
      {:ok, %{"error" => %{"code" => code} = details}} when not is_nil(code) ->
        message = details["message"] || "Request failed with HTTP #{response.status}."

        Error.new(
          message,
          to_string(code),
          fields ++ [details: details, job_id: details["jobId"]]
        )

      _ ->
        Error.new(
          "Request failed with HTTP #{response.status}.",
          "HTTP_#{response.status}",
          fields
        )
    end
  end

  defp parse_retry_after(nil), do: nil

  defp parse_retry_after(value) do
    case Float.parse(String.trim(value)) do
      {seconds, ""} when seconds >= 0 ->
        if seconds == trunc(seconds), do: trunc(seconds), else: seconds

      _ ->
        nil
    end
  end

  defp backoff_ms(%Error{retry_after: nil}, n),
    do: round((0.5 * 2 ** n + :rand.uniform() * 0.25) * 1000)

  defp backoff_ms(error, _n), do: retry_wait_ms(error)

  defp default_headers(client, payload) do
    headers = [
      {"Authorization", "Bearer " <> client.api_key},
      {"User-Agent", "youtubetranscript-net-elixir/" <> YouTubeTranscriptNet.version()},
      {"Accept", "application/json"}
    ]

    if payload, do: headers ++ [{"Content-Type", "application/json"}], else: headers
  end

  defp build_url(url, query) do
    pairs = for {key, value} <- query, not is_nil(value), do: {to_string(key), to_string(value)}
    if pairs == [], do: url, else: url <> "?" <> URI.encode_query(pairs)
  end
end
