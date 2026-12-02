# End-to-end check against a running API (SPEC.md section 5 of the SDK repo set).
#
#     YTT_API_KEY=ytt_... mix run examples/e2e.exs
#
# Prints one "ok <step>" line per step and exits non-zero on the first failure.

alias YouTubeTranscriptNet.{Account, Batches, Error, Transcripts}

defmodule E2E do
  def check(true, _message), do: :ok
  def check(_, message), do: raise("check failed: #{message}")

  def ok!({:ok, value}), do: value
  def ok!({:error, error}), do: raise("unexpected error #{error.code}: #{error.message}")

  def step(name, fun) do
    fun.()
    IO.puts("ok #{name}")
  rescue
    e ->
      IO.puts(:stderr, "FAILED #{name}: #{Exception.message(e)}")
      System.halt(1)
  end

  def expect_error({:error, %Error{} = e}, code, status) do
    check(e.code == code, "expected #{code}, got #{e.code}")
    check(status == nil or e.status == status, "expected status #{status}, got #{e.status}")
    e
  end

  def expect_error(other, code, _), do: raise("expected #{code}, got #{inspect(other)}")
end

video = "https://www.youtube.com/watch?v=jNQXAC9IVRw"
client = YouTubeTranscriptNet.new!()

E2E.step("1 usage", fn ->
  usage = E2E.ok!(Account.usage(client))
  E2E.check(is_number(usage["credits"]["available"]), "credits.available")
end)

E2E.step("2 info", fn ->
  info = E2E.ok!(Transcripts.info(client, video))
  E2E.check(is_binary(info["title"]) and info["title"] != "", "title")
end)

E2E.step("3 get json", fn ->
  result = E2E.ok!(Transcripts.get(client, "jNQXAC9IVRw"))
  E2E.check(result.status == "success", "status")
  E2E.check(result.transcript != nil and result.transcript.segments != [], "segments")
  E2E.check(hd(result.transcript.segments).start != nil, "start")
end)

E2E.step("4 get text", fn ->
  result = E2E.ok!(Transcripts.get(client, "https://youtu.be/jNQXAC9IVRw", format: "text"))
  E2E.check(is_binary(result.text) and result.text != "", "text")
end)

E2E.step("5 download", fn ->
  E2E.check(E2E.ok!(Transcripts.download(client, "jNQXAC9IVRw", format: "srt")) =~ "-->", "srt")

  E2E.check(
    String.starts_with?(
      E2E.ok!(Transcripts.download(client, "jNQXAC9IVRw", format: "vtt")),
      "WEBVTT"
    ),
    "vtt"
  )
end)

E2E.step("6 list", fn ->
  page = E2E.ok!(Transcripts.list(client, page_size: 5))
  E2E.check(is_list(page["transcripts"]) and page["total"] >= 1, "list")
end)

E2E.step("7 batch", fn ->
  batch = E2E.ok!(Batches.create(client, items: [video, "https://youtu.be/9bZkp7q19f0"]))
  done = E2E.ok!(Batches.wait(client, batch["id"], poll_interval: 2_000))
  E2E.check(done["batch"]["status"] == "completed", "status #{done["batch"]["status"]}")
  E2E.check(String.starts_with?(E2E.ok!(Batches.export(client, batch["id"])), "PK"), "zip")
  E2E.check(E2E.ok!(Batches.delete(client, batch["id"]))["removed"] == true, "removed")
end)

E2E.step("8 errors", fn ->
  e =
    E2E.expect_error(
      Transcripts.get(client, "https://www.youtube.com/watch?v=xxxxxxxxxxx"),
      "INVALID_VIDEO",
      400
    )

  E2E.check(is_binary(e.request_id) and e.request_id != "", "request id")
  bad = YouTubeTranscriptNet.new!(api_key: "ytt_" <> String.duplicate("A", 43))
  E2E.expect_error(Account.usage(bad), "INVALID_API_KEY", 401)
end)

E2E.step("9 missing key", fn ->
  System.delete_env("YTT_API_KEY")
  E2E.expect_error(YouTubeTranscriptNet.new(), "API_KEY_REQUIRED", 0)
end)
