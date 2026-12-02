defmodule YouTubeTranscriptNet.Segment do
  @moduledoc "One line of a transcript: `start` and `duration` are seconds."
  defstruct [:text, :start, :duration]
  @type t :: %__MODULE__{text: String.t(), start: number() | nil, duration: number() | nil}
end

defmodule YouTubeTranscriptNet.Transcript do
  @moduledoc "A saved transcript. `raw` is the original JSON object (string keys)."
  defstruct [
    :platform,
    :external_id,
    :lang,
    :origin,
    :title,
    :channel,
    :duration_sec,
    segments: [],
    raw: %{}
  ]

  @type t :: %__MODULE__{
          platform: String.t() | nil,
          external_id: String.t() | nil,
          lang: String.t() | nil,
          origin: String.t() | nil,
          title: String.t() | nil,
          channel: String.t() | nil,
          duration_sec: number() | nil,
          segments: [YouTubeTranscriptNet.Segment.t()],
          raw: map()
        }
end

defmodule YouTubeTranscriptNet.TranscriptResult do
  @moduledoc """
  A finished transcript (`status == "success"`). `text` is set when you asked for
  `format: "text"`; fields the SDK does not model stay available in `raw`.
  """
  defstruct [
    :status,
    :job_id,
    :language,
    :format,
    :cached,
    :length_seconds,
    :length_text,
    :transcript,
    :text,
    :metadata,
    raw: %{}
  ]

  @type t :: %__MODULE__{
          status: String.t(),
          job_id: String.t() | nil,
          language: String.t() | nil,
          format: String.t() | nil,
          cached: boolean() | nil,
          length_seconds: number() | nil,
          length_text: String.t() | nil,
          transcript: YouTubeTranscriptNet.Transcript.t() | nil,
          text: String.t() | nil,
          metadata: map() | nil,
          raw: map()
        }
end

defmodule YouTubeTranscriptNet.Job do
  @moduledoc "A transcript that is still being made (`status` is `pending` or `processing`), or a failed one."
  defstruct [:status, :job_id, :stage, :error, raw: %{}]

  @type t :: %__MODULE__{
          status: String.t(),
          job_id: String.t() | nil,
          stage: String.t() | nil,
          error: map() | nil,
          raw: map()
        }
end

defmodule YouTubeTranscriptNet.Models do
  @moduledoc false
  alias YouTubeTranscriptNet.{Job, Segment, Transcript, TranscriptResult}

  # A success body becomes a TranscriptResult, anything else a Job.
  def transcript_or_job(%{"status" => "success"} = body) do
    %TranscriptResult{
      status: body["status"],
      job_id: body["jobId"],
      language: body["language"],
      format: body["format"],
      cached: body["cached"],
      length_seconds: body["lengthSeconds"],
      length_text: body["lengthText"],
      transcript: transcript(body["transcript"]),
      text: body["text"],
      metadata: body["metadata"],
      raw: body
    }
  end

  def transcript_or_job(body) do
    %Job{
      status: body["status"],
      job_id: body["jobId"],
      stage: body["stage"],
      error: body["error"],
      raw: body
    }
  end

  defp transcript(%{} = t) do
    %Transcript{
      platform: t["platform"],
      external_id: t["externalId"],
      lang: t["lang"],
      origin: t["origin"],
      title: t["title"],
      channel: t["channel"],
      duration_sec: t["durationSec"],
      segments:
        for(
          s <- t["segments"] || [],
          do: %Segment{text: s["text"], start: s["start"], duration: s["duration"]}
        ),
      raw: t
    }
  end

  defp transcript(_), do: nil
end
