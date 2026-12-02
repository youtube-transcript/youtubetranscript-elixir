defmodule YouTubeTranscriptNet.TranscriptsTest do
  use ExUnit.Case, async: true

  alias YouTubeTranscriptNet.{
    Error,
    Fake,
    Job,
    Segment,
    Transcript,
    TranscriptResult,
    Transcripts
  }

  test "get returns a finished transcript straight away" do
    client = Fake.client([Fake.json(200, Fake.success())])

    assert {:ok, %TranscriptResult{} = r} =
             Transcripts.get(client, "https://youtu.be/jNQXAC9IVRw",
               language: "en",
               include_timestamp: true
             )

    assert r.status == "success"
    assert r.job_id == "job_1"
    assert r.cached == true
    assert r.length_seconds == 19

    assert %Transcript{external_id: "jNQXAC9IVRw", duration_sec: 19, title: "Me at the zoo"} =
             r.transcript

    assert [%Segment{text: "All right", start: 1.2, duration: 2.0}] = r.transcript.segments
    assert r.raw["extraField"] == "kept"

    [call] = Fake.calls()
    assert call.method == :post
    assert call.url == "https://api.test/v1/transcript"
    assert call.headers["content-type"] == "application/json"

    assert call.body == %{
             "url" => "https://youtu.be/jNQXAC9IVRw",
             "waitMs" => 10_000,
             "language" => "en",
             "includeTimestamp" => true
           }
  end

  test "format text puts the text in result.text" do
    client =
      Fake.client([
        Fake.json(200, %{"status" => "success", "format" => "text", "text" => "hello"})
      ])

    assert {:ok, %TranscriptResult{text: "hello", transcript: nil}} =
             Transcripts.get(client, "x", format: "text")

    assert hd(Fake.calls()).body["format"] == "text"
  end

  test "get polls a pending job until it succeeds" do
    client =
      Fake.client([
        Fake.json(202, %{"status" => "pending", "jobId" => "job/1"}),
        Fake.json(200, %{"status" => "processing", "jobId" => "job/1", "stage" => "asr"}),
        Fake.json(200, Fake.success(%{"jobId" => "job/1"}))
      ])

    assert {:ok, %TranscriptResult{job_id: "job/1"}} =
             Transcripts.get(client, "x", poll_interval: 1_500)

    urls = Enum.map(Fake.calls(), & &1.url)
    assert Enum.drop(urls, 1) == List.duplicate("https://api.test/v1/transcript/job/job%2F1", 2)
    assert Fake.sleeps() == [1_500, 1_500]
  end

  test "a 429 while polling waits for Retry-After and keeps polling" do
    client =
      Fake.client(
        [
          Fake.json(202, %{"status" => "pending", "jobId" => "j"}),
          Fake.api_error(429, "RATE_LIMITED", %{}, %{"retry-after" => "4"}),
          Fake.json(200, Fake.success())
        ],
        max_retries: 0
      )

    assert {:ok, %TranscriptResult{}} = Transcripts.get(client, "x")
    assert Fake.sleeps() == [2_000, 4_000, 2_000]
  end

  test "a failed job returns its error code, status 0 and the job id" do
    client =
      Fake.client([
        Fake.json(202, %{"status" => "pending", "jobId" => "j9"}),
        Fake.json(200, %{
          "status" => "failed",
          "jobId" => "j9",
          "error" => %{"code" => "NO_TRANSCRIPT", "message" => "No captions"}
        })
      ])

    assert {:error,
            %Error{code: "NO_TRANSCRIPT", status: 0, job_id: "j9", message: "No captions"} = e} =
             Transcripts.get(client, "x")

    assert e.details["code"] == "NO_TRANSCRIPT"
  end

  test "a failed job without an error object is TRANSCRIPT_FAILED" do
    client = Fake.client([Fake.json(200, %{"status" => "failed", "jobId" => "j"})])

    assert {:error, %Error{code: "TRANSCRIPT_FAILED", status: 0, job_id: "j", details: nil}} =
             Transcripts.get(client, "x")
  end

  test "get gives up with TIMEOUT and the job id" do
    client = Fake.client([Fake.json(202, %{"status" => "pending", "jobId" => "slow"})])

    assert {:error, %Error{code: "TIMEOUT", status: 0, job_id: "slow"}} =
             Transcripts.get(client, "x", timeout: 0)
  end

  test "a non-retryable error while polling is returned" do
    client =
      Fake.client([
        Fake.json(202, %{"status" => "pending", "jobId" => "j"}),
        Fake.api_error(404, "JOB_NOT_FOUND")
      ])

    assert {:error, %Error{code: "JOB_NOT_FOUND", status: 404}} = Transcripts.get(client, "x")
  end

  test "submit sends once and returns the first answer" do
    client =
      Fake.client([
        Fake.json(202, %{"status" => "pending", "jobId" => "j1", "stage" => "queued"})
      ])

    assert {:ok, %Job{status: "pending", job_id: "j1", stage: "queued"}} =
             Transcripts.submit(client, "x", wait_ms: 0, confirm_credits: true)

    assert hd(Fake.calls()).body == %{"url" => "x", "waitMs" => 0, "confirmCredits" => true}
  end

  test "job, info and list" do
    client =
      Fake.client([
        Fake.json(200, %{"status" => "processing", "jobId" => "j"}),
        Fake.json(200, %{"title" => "Me at the zoo", "languages" => []}),
        Fake.json(200, %{
          "transcripts" => [],
          "total" => 0,
          "page" => 2,
          "pageSize" => 5,
          "langs" => []
        })
      ])

    assert {:ok, %Job{status: "processing"}} = Transcripts.job(client, "j")

    assert {:ok, %{"title" => "Me at the zoo"}} =
             Transcripts.info(client, "https://www.youtube.com/watch?v=a b")

    assert {:ok, %{"total" => 0}} = Transcripts.list(client, page: 2, page_size: 5, q: "zoo")

    [_, info, list] = Fake.calls()

    assert info.url ==
             "https://api.test/v1/transcript/info?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Da+b"

    assert list.url == "https://api.test/v1/library/transcripts?q=zoo&page=2&pageSize=5"
  end

  test "download returns the file as a string" do
    srt = "1\n00:00:01,200 --> 00:00:03,200\nAll right\n"
    client = Fake.client([Fake.raw(200, srt, %{"content-type" => "application/x-subrip"})])

    assert {:ok, ^srt} =
             Transcripts.download(client, "jNQXAC9IVRw", format: "srt", language: "en")

    assert hd(Fake.calls()).url ==
             "https://api.test/v1/library/transcripts/youtube/jNQXAC9IVRw/download?format=srt&language=en"
  end

  test "download defaults to txt; delete sends DELETE" do
    client = Fake.client([Fake.raw(200, "All right"), Fake.json(200, %{"removed" => true})])
    assert {:ok, "All right"} = Transcripts.download(client, "abc")
    assert {:ok, %{"removed" => true}} = Transcripts.delete(client, "abc", language: "en")
    [download, delete] = Fake.calls()
    assert download.url =~ "?format=txt"
    assert delete.method == :delete
    assert delete.url == "https://api.test/v1/library/transcripts/youtube/abc?language=en"
  end

  test "unknown options are rejected" do
    client = Fake.client([])
    assert_raise ArgumentError, fn -> Transcripts.get(client, "x", langauge: "en") end
  end
end
