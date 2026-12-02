defmodule YouTubeTranscriptNet.Transport.Httpc do
  @moduledoc """
  The default transport, built on Erlang's `:httpc`: no dependencies. HTTPS verifies the
  server certificate against the operating system's CA store.
  """

  @doc "See `YouTubeTranscriptNet.Transport`."
  @spec request(atom(), String.t(), [{String.t(), String.t()}], binary() | nil, non_neg_integer()) ::
          {:ok, YouTubeTranscriptNet.Transport.response()} | {:error, term()}
  def request(method, url, headers, body, timeout) do
    {:ok, _} = Application.ensure_all_started([:inets, :ssl])

    {content_type, headers} = pop_content_type(headers)
    url = String.to_charlist(url)

    headers =
      Enum.map(headers, fn {name, value} ->
        {String.to_charlist(name), String.to_charlist(value)}
      end)

    request =
      case method do
        :post ->
          {url, headers, String.to_charlist(content_type || "application/json"), body || ""}

        _ ->
          {url, headers}
      end

    http_options =
      [timeout: timeout, connect_timeout: timeout, autoredirect: false] ++ ssl_options(url)

    case :httpc.request(method, request, http_options, body_format: :binary) do
      {:ok, {{_version, status, _reason}, response_headers, response_body}} ->
        {:ok,
         %{
           status: status,
           headers:
             Map.new(response_headers, fn {k, v} ->
               {k |> to_string() |> String.downcase(), to_string(v)}
             end),
           body: response_body
         }}

      {:error, reason} ->
        if timeout?(reason), do: {:error, :timeout}, else: {:error, reason}
    end
  end

  defp pop_content_type(headers) do
    {matches, rest} =
      Enum.split_with(headers, fn {name, _} -> String.downcase(name) == "content-type" end)

    case matches do
      [{_, value} | _] -> {value, rest}
      [] -> {nil, rest}
    end
  end

  defp ssl_options(~c"https://" ++ _) do
    [
      ssl: [
        verify: :verify_peer,
        cacerts: :public_key.cacerts_get(),
        depth: 4,
        customize_hostname_check: [match_fun: :public_key.pkix_verify_hostname_match_fun(:https)]
      ]
    ]
  end

  defp ssl_options(_), do: []

  defp timeout?(:timeout), do: true
  defp timeout?({:failed_connect, details}), do: Enum.any?(details, &match?({_, _, :timeout}, &1))
  defp timeout?(_), do: false
end
