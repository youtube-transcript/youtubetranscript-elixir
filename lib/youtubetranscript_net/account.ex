defmodule YouTubeTranscriptNet.Account do
  @moduledoc "Credits and limits of the account the API key belongs to."

  alias YouTubeTranscriptNet.{Client, Error, HTTP}

  @doc """
  `GET /v1/usage`. Returns `%{"credits" => %{"balance", "freeToday", "available",
  "hasPurchased"}, "batch" => ..., "limits" => ...}`.
  """
  @spec usage(Client.t()) :: {:ok, map()} | {:error, Error.t()}
  def usage(%Client{} = client), do: HTTP.json(client, :get, "/v1/usage", retry: true)
end
