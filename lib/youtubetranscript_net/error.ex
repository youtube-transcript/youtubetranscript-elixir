defmodule YouTubeTranscriptNet.Error do
  @moduledoc """
  The only error the SDK returns (and raises from `YouTubeTranscriptNet.new!/1`).

    * `:status` - HTTP status, `0` for errors raised locally
    * `:code` - the server's `error.code`, or `HTTP_<status>`, `NETWORK_ERROR`, `TIMEOUT`,
      `API_KEY_REQUIRED`, `INVALID_REQUEST`, `INVALID_RESPONSE`, `TRANSCRIPT_FAILED`
    * `:message` - a readable message
    * `:request_id` - the `X-Request-Id` response header; include it when you contact support
    * `:retry_after` - seconds from `Retry-After`, or `nil`
    * `:details` - the server's `error` object as-is (`"availableLanguages"`, `"creditsRequired"`, ...)
    * `:job_id` - set on `TIMEOUT` and failed jobs when a job was involved
    * `:retryable` - `true` for 429, 5xx and `NETWORK_ERROR`
  """

  defexception [
    :message,
    :code,
    status: 0,
    request_id: nil,
    retry_after: nil,
    details: nil,
    job_id: nil,
    retryable: false
  ]

  @type t :: %__MODULE__{
          message: String.t(),
          code: String.t(),
          status: non_neg_integer(),
          request_id: String.t() | nil,
          retry_after: number() | nil,
          details: map() | nil,
          job_id: String.t() | nil,
          retryable: boolean()
        }

  @doc false
  @spec new(String.t(), String.t(), keyword()) :: t()
  def new(message, code, fields \\ []) do
    error = struct!(__MODULE__, [message: message, code: code] ++ fields)
    %{error | retryable: retryable?(error)}
  end

  @doc "True for 429, 5xx and `NETWORK_ERROR`."
  @spec retryable?(t()) :: boolean()
  def retryable?(%__MODULE__{status: status, code: code}) do
    status == 429 or status in 500..599 or code == "NETWORK_ERROR"
  end
end
