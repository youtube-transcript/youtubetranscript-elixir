defmodule YouTubeTranscriptNet.Client do
  @moduledoc """
  A configured client. Build it with `YouTubeTranscriptNet.new/1`; its fields are not
  part of the public API. `inspect/1` never shows the API key.
  """

  @enforce_keys [:api_key, :base_url, :timeout, :max_retries, :transport, :sleep]
  defstruct @enforce_keys

  @type t :: %__MODULE__{
          api_key: String.t(),
          base_url: String.t(),
          timeout: non_neg_integer(),
          max_retries: non_neg_integer(),
          transport: YouTubeTranscriptNet.Transport.t(),
          sleep: (non_neg_integer() -> any())
        }

  defimpl Inspect do
    def inspect(client, _opts), do: "#YouTubeTranscriptNet.Client<#{client.base_url}>"
  end
end
