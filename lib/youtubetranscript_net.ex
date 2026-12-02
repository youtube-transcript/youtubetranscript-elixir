defmodule YouTubeTranscriptNet do
  @moduledoc """
  Elixir client for the [YouTubeTranscript.net API](https://youtubetranscript.net/docs/api).

      {:ok, client} = YouTubeTranscriptNet.new()   # reads YTT_API_KEY
      {:ok, result} = YouTubeTranscriptNet.Transcripts.get(client, "https://www.youtube.com/watch?v=jNQXAC9IVRw")

  Every call returns `{:ok, value}` or `{:error, %YouTubeTranscriptNet.Error{}}`.
  The calls live in `YouTubeTranscriptNet.Transcripts`, `YouTubeTranscriptNet.Batches`
  and `YouTubeTranscriptNet.Account`.
  """

  alias YouTubeTranscriptNet.{Client, Error}

  @version Mix.Project.config()[:version]
  @default_base_url "https://api.youtubetranscript.net"

  @doc "The SDK version."
  @spec version() :: String.t()
  def version, do: @version

  @doc """
  Builds a client.

  Options:

    * `:api_key` - defaults to the `YTT_API_KEY` environment variable. Without either,
      returns an error with code `API_KEY_REQUIRED` and sends nothing.
    * `:base_url` - defaults to `YTT_BASE_URL`, then `#{@default_base_url}`.
    * `:timeout` - milliseconds for one HTTP request (default `60_000`).
    * `:max_retries` - automatic retries for retryable failures (default `2`).
    * `:transport` - a 5-arity function, see `YouTubeTranscriptNet.Transport`.
    * `:sleep` - a 1-arity function taking milliseconds (tests pass a fake).
  """
  @spec new(keyword()) :: {:ok, Client.t()} | {:error, Error.t()}
  def new(opts \\ []) do
    opts =
      Keyword.validate!(opts, [
        :api_key,
        :base_url,
        :transport,
        :sleep,
        timeout: 60_000,
        max_retries: 2
      ])

    case present(opts[:api_key]) || present(System.get_env("YTT_API_KEY")) do
      nil ->
        {:error, Error.new("No API key. Pass :api_key or set YTT_API_KEY.", "API_KEY_REQUIRED")}

      key ->
        base_url =
          (present(opts[:base_url]) || present(System.get_env("YTT_BASE_URL")) ||
             @default_base_url)
          |> String.trim_trailing("/")

        {:ok,
         %Client{
           api_key: key,
           base_url: base_url,
           timeout: opts[:timeout],
           max_retries: opts[:max_retries],
           transport: opts[:transport] || (&YouTubeTranscriptNet.Transport.Httpc.request/5),
           sleep: opts[:sleep] || (&Process.sleep/1)
         }}
    end
  end

  @doc "Same as `new/1`, but raises `YouTubeTranscriptNet.Error`."
  @spec new!(keyword()) :: Client.t()
  def new!(opts \\ []) do
    case new(opts) do
      {:ok, client} -> client
      {:error, error} -> raise error
    end
  end

  defp present(nil), do: nil

  defp present(value) do
    case value |> to_string() |> String.trim() do
      "" -> nil
      trimmed -> trimmed
    end
  end
end
