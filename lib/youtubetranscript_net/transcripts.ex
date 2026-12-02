defmodule YouTubeTranscriptNet.Transcripts do
  @moduledoc """
  Transcripts of single videos, and your transcript library.

  `video` is a YouTube link (watch, youtu.be, Shorts) or an 11-character video id.
  `language` is a priority list such as `"en"`, `"pt-BR,pt"`, `"auto"` (the video's own
  captions) or `"asr"` (speech-to-text when there are no captions).
  """

  alias YouTubeTranscriptNet.{Client, Error, HTTP, Job, Models, TranscriptResult}

  @request_options [:language, :format, :include_timestamp, :send_metadata, :confirm_credits]

  @doc """
  Gets a transcript and waits for it: `POST /v1/transcript`, then polls the job while it
  is pending (speech-to-text, long videos).

  Options: `:language`, `:format` (`"json"` default, or `"text"` for `result.text`),
  `:include_timestamp`, `:send_metadata`, `:confirm_credits` (accept a cost above 10
  credits), `:timeout` (ms to wait in total, default `300_000`), `:poll_interval`
  (ms, default `2_000`).

  Errors: `TIMEOUT` (with `job_id`) when the job is not done in time; a failed job returns
  its own `error.code` (or `TRANSCRIPT_FAILED`) with `status: 0` and `job_id`.
  """
  @spec get(Client.t(), String.t(), keyword()) ::
          {:ok, TranscriptResult.t()} | {:error, Error.t()}
  def get(%Client{} = client, video, opts \\ []) do
    opts = Keyword.validate!(opts, @request_options ++ [timeout: 300_000, poll_interval: 2_000])
    {timeout, opts} = Keyword.pop!(opts, :timeout)
    {poll_interval, opts} = Keyword.pop!(opts, :poll_interval)

    with {:ok, first} <- post_transcript(client, video, Keyword.put(opts, :wait_ms, 10_000)) do
      deadline = HTTP.now_ms() + timeout
      poll(client, first, first.job_id, deadline, timeout, poll_interval)
    end
  end

  @doc """
  Sends the request once and returns the first answer as-is: a `TranscriptResult`
  (`status: "success"`) or a `Job` (`pending` / `processing`, with `job_id`).

  Options: those of `get/3` except `:timeout` and `:poll_interval`, plus `:wait_ms`
  (how long the server may hold the request, up to `10_000`).
  """
  @spec submit(Client.t(), String.t(), keyword()) ::
          {:ok, TranscriptResult.t() | Job.t()} | {:error, Error.t()}
  def submit(%Client{} = client, video, opts \\ []) do
    post_transcript(client, video, Keyword.validate!(opts, [:wait_ms | @request_options]))
  end

  @doc "`GET /v1/transcript/job/{job_id}`: a `TranscriptResult` once finished, otherwise a `Job`."
  @spec job(Client.t(), String.t()) :: {:ok, TranscriptResult.t() | Job.t()} | {:error, Error.t()}
  def job(%Client{} = client, job_id) do
    with {:ok, body} <-
           HTTP.json(client, :get, "/v1/transcript/job/" <> HTTP.path_segment(job_id),
             retry: true
           ) do
      {:ok, Models.transcript_or_job(body)}
    end
  end

  @doc "`GET /v1/transcript/info`: video details and caption languages. Free."
  @spec info(Client.t(), String.t()) :: {:ok, map()} | {:error, Error.t()}
  def info(%Client{} = client, video) do
    HTTP.json(client, :get, "/v1/transcript/info", query: [url: video], retry: true)
  end

  @doc """
  `GET /v1/library/transcripts`. Returns `%{"transcripts", "total", "page", "pageSize", "langs"}`.

  Options: `:q`, `:lang`, `:sort`, `:page`, `:page_size`.
  """
  @spec list(Client.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def list(%Client{} = client, opts \\ []) do
    opts = Keyword.validate!(opts, [:q, :lang, :sort, :page, :page_size])

    HTTP.json(client, :get, "/v1/library/transcripts",
      query: [
        q: opts[:q],
        lang: opts[:lang],
        sort: opts[:sort],
        page: opts[:page],
        pageSize: opts[:page_size]
      ],
      retry: true
    )
  end

  @doc """
  Downloads a saved transcript as a string. Options: `:format` (`"txt"` default, `"srt"`,
  `"vtt"`, `"json"`, `"md"`), `:language`.
  """
  @spec download(Client.t(), String.t(), keyword()) :: {:ok, String.t()} | {:error, Error.t()}
  def download(%Client{} = client, video_id, opts \\ []) do
    opts = Keyword.validate!(opts, [:language, format: "txt"])
    path = "/v1/library/transcripts/youtube/#{HTTP.path_segment(video_id)}/download"

    with {:ok, response} <-
           HTTP.request(client, :get, path,
             query: [format: opts[:format], language: opts[:language]],
             retry: true
           ) do
      {:ok, response.body}
    end
  end

  @doc "`DELETE /v1/library/transcripts/youtube/{video_id}`. Returns `%{\"removed\" => true}`. Option: `:language`."
  @spec delete(Client.t(), String.t(), keyword()) :: {:ok, map()} | {:error, Error.t()}
  def delete(%Client{} = client, video_id, opts \\ []) do
    opts = Keyword.validate!(opts, [:language])

    HTTP.json(client, :delete, "/v1/library/transcripts/youtube/" <> HTTP.path_segment(video_id),
      query: [language: opts[:language]],
      retry: true
    )
  end

  defp post_transcript(client, video, opts) do
    body =
      %{
        url: video,
        waitMs: opts[:wait_ms],
        language: opts[:language],
        format: opts[:format],
        includeTimestamp: opts[:include_timestamp],
        sendMetadata: opts[:send_metadata],
        confirmCredits: opts[:confirm_credits]
      }
      |> Map.reject(fn {_, value} -> is_nil(value) end)

    # One key per call: automatic retries reuse it, so the server never runs or charges twice.
    headers = [{"Idempotency-Key", uuid4()}]

    with {:ok, decoded} <-
           HTTP.json(client, :post, "/v1/transcript", body: body, headers: headers, retry: true) do
      {:ok, Models.transcript_or_job(decoded)}
    end
  end

  defp poll(_client, %TranscriptResult{} = result, _job_id, _deadline, _timeout, _interval),
    do: {:ok, result}

  defp poll(_client, %Job{status: "failed"} = job, _job_id, _deadline, _timeout, _interval),
    do: {:error, failed_job_error(job)}

  defp poll(client, current, job_id, deadline, timeout, interval) do
    remaining = deadline - HTTP.now_ms()

    if remaining <= 0 do
      {:error,
       Error.new("The transcript was not ready after #{timeout} ms.", "TIMEOUT", job_id: job_id)}
    else
      client.sleep.(min(interval, remaining))

      case job(client, job_id) do
        {:ok, next} ->
          poll(client, next, job_id, deadline, timeout, interval)

        {:error, %Error{status: 429} = error} ->
          client.sleep.(min(HTTP.retry_wait_ms(error), max(deadline - HTTP.now_ms(), 0)))
          poll(client, current, job_id, deadline, timeout, interval)

        {:error, error} ->
          {:error, error}
      end
    end
  end

  defp failed_job_error(%Job{} = job) do
    details = if is_map(job.error) and map_size(job.error) > 0, do: job.error
    error = details || %{}

    Error.new(
      error["message"] || "The transcript job failed.",
      to_string(error["code"] || "TRANSCRIPT_FAILED"),
      status: 0,
      details: details,
      job_id: job.job_id
    )
  end

  defp uuid4 do
    <<a::48, _::4, b::12, _::2, c::62>> = :crypto.strong_rand_bytes(16)
    <<u0::32, u1::16, u2::16, u3::16, u4::48>> = <<a::48, 4::4, b::12, 2::2, c::62>>

    :io_lib.format("~8.16.0b-~4.16.0b-~4.16.0b-~4.16.0b-~12.16.0b", [u0, u1, u2, u3, u4])
    |> IO.iodata_to_binary()
  end
end
