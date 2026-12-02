defmodule YouTubeTranscriptNet.Batches do
  @moduledoc """
  Bulk transcription of many videos, a playlist or a channel. Available once the account
  has bought a credit pack.
  """

  alias YouTubeTranscriptNet.{Client, Error, HTTP}

  @doc """
  `POST /v1/batch` with exactly one of `:items` (a list of links), `:playlist` or
  `:channel`; also `:language`, `:limit`, `:name`. Returns the batch map.

  Never retried automatically: a repeat could charge twice. Passing none or more than one
  source returns `INVALID_REQUEST` without sending anything.
  """
  @spec create(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def create(%Client{} = client, opts) do
    opts = Keyword.validate!(opts, [:items, :playlist, :channel, :language, :limit, :name])

    if Enum.count([:items, :playlist, :channel], &(not is_nil(opts[&1]))) != 1 do
      {:error, Error.new("Pass exactly one of :items, :playlist or :channel.", "INVALID_REQUEST")}
    else
      body =
        %{
          items: opts[:items] && Enum.map(opts[:items], &%{url: &1}),
          playlist: opts[:playlist],
          channel: opts[:channel],
          language: opts[:language],
          limit: opts[:limit],
          name: opts[:name]
        }
        |> Map.reject(fn {_, value} -> is_nil(value) end)

      with {:ok, decoded} <- HTTP.json(client, :post, "/v1/batch", body: body) do
        {:ok, decoded["batch"]}
      end
    end
  end

  @doc """
  `GET /v1/batch/{batch_id}`. Returns `%{"batch", "items", "nextPageToken"}`.
  Options: `:max_results`, `:page_token`.
  """
  @spec get(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def get(%Client{} = client, batch_id, opts \\ []) do
    opts = Keyword.validate!(opts, [:max_results, :page_token])

    HTTP.json(client, :get, "/v1/batch/" <> HTTP.path_segment(batch_id),
      query: [maxResults: opts[:max_results], pageToken: opts[:page_token]],
      retry: true
    )
  end

  @doc """
  Polls `get/3` until the batch is `completed` or `failed` and returns that last answer.
  Options: `:timeout` (ms, default `1_800_000`), `:poll_interval` (ms, default `3_000`).
  Returns `TIMEOUT` when the batch is not finished in time.
  """
  @spec wait(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def wait(%Client{} = client, batch_id, opts \\ []) do
    opts = Keyword.validate!(opts, timeout: 1_800_000, poll_interval: 3_000)

    wait_loop(
      client,
      batch_id,
      HTTP.now_ms() + opts[:timeout],
      opts[:timeout],
      opts[:poll_interval]
    )
  end

  @doc """
  `GET /v1/batch/{batch_id}/export`. Returns the file as a binary (zip by default).
  Options: `:format` (`"zip"`, `"csv"`, `"txt"`, `"json"`, `"srt"`, `"vtt"`), `:files`,
  `:timestamps` (boolean).
  """
  @spec export(Client.t(), String.t(), keyword()) :: {:ok, binary()} | {:error, Error.t()}
  def export(%Client{} = client, batch_id, opts \\ []) do
    opts = Keyword.validate!(opts, [:files, :timestamps, format: "zip"])

    with {:ok, response} <-
           HTTP.request(client, :get, "/v1/batch/#{HTTP.path_segment(batch_id)}/export",
             query: [format: opts[:format], files: opts[:files], timestamps: opts[:timestamps]],
             retry: true
           ) do
      {:ok, response.body}
    end
  end

  @doc "`POST /v1/batch/{batch_id}/retry`. Never retried automatically. Returns `%{\"batch\", \"retried\", \"credits\"}`."
  @spec retry(Client.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def retry(%Client{} = client, batch_id) do
    HTTP.json(client, :post, "/v1/batch/#{HTTP.path_segment(batch_id)}/retry")
  end

  @doc "`DELETE /v1/library/batches/{batch_id}`. Returns `%{\"removed\" => true}`."
  @spec delete(Client.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def delete(%Client{} = client, batch_id) do
    HTTP.json(client, :delete, "/v1/library/batches/" <> HTTP.path_segment(batch_id), retry: true)
  end

  defp wait_loop(client, batch_id, deadline, timeout, interval) do
    case get(client, batch_id) do
      {:ok, %{"batch" => %{"status" => status}} = result}
      when status in ["completed", "failed"] ->
        {:ok, result}

      {:ok, _running} ->
        sleep_then_retry(client, batch_id, deadline, timeout, interval, interval)

      {:error, %Error{status: 429} = error} ->
        client.sleep.(min(HTTP.retry_wait_ms(error), max(deadline - HTTP.now_ms(), 0)))
        sleep_then_retry(client, batch_id, deadline, timeout, interval, interval)

      {:error, error} ->
        {:error, error}
    end
  end

  defp sleep_then_retry(client, batch_id, deadline, timeout, interval, pause) do
    remaining = deadline - HTTP.now_ms()

    if remaining <= 0 do
      {:error,
       Error.new("The batch was not finished after #{timeout} ms.", "TIMEOUT",
         details: %{"batchId" => batch_id}
       )}
    else
      client.sleep.(min(pause, remaining))
      wait_loop(client, batch_id, deadline, timeout, interval)
    end
  end
end
