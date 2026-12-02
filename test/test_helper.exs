ExUnit.start()

defmodule YouTubeTranscriptNet.Fake do
  @moduledoc false
  # A scripted transport: each call pops the next response and records the request.
  # Everything runs in the test process, so the process dictionary is enough.

  def client(responses, opts \\ []) do
    Process.put(:fake_responses, responses)
    Process.put(:fake_calls, [])
    Process.put(:fake_sleeps, [])

    transport = fn method, url, headers, body, timeout ->
      call = %{
        method: method,
        url: url,
        headers: Map.new(headers, fn {k, v} -> {String.downcase(k), v} end),
        body: body && JSON.decode!(body),
        timeout: timeout
      }

      Process.put(:fake_calls, Process.get(:fake_calls) ++ [call])

      case Process.get(:fake_responses) do
        [next | rest] ->
          Process.put(:fake_responses, rest)
          next

        [] ->
          raise "unexpected request #{method} #{url}"
      end
    end

    sleep = fn ms -> Process.put(:fake_sleeps, Process.get(:fake_sleeps) ++ [ms]) end

    YouTubeTranscriptNet.new!(
      [api_key: "ytt_test", base_url: "https://api.test", transport: transport, sleep: sleep] ++
        opts
    )
  end

  def calls, do: Process.get(:fake_calls)
  def sleeps, do: Process.get(:fake_sleeps)

  def json(status, body, headers \\ %{}) do
    {:ok,
     %{
       status: status,
       headers:
         Map.merge(%{"content-type" => "application/json", "x-request-id" => "req_1"}, headers),
       body: JSON.encode!(body)
     }}
  end

  def raw(status, body, headers \\ %{}),
    do: {:ok, %{status: status, headers: headers, body: body}}

  def api_error(status, code, extra \\ %{}, headers \\ %{}) do
    json(
      status,
      %{"error" => Map.merge(%{"code" => code, "message" => "#{code} message"}, extra)},
      headers
    )
  end

  def success(extra \\ %{}) do
    Map.merge(
      %{
        "status" => "success",
        "jobId" => "job_1",
        "language" => "en",
        "format" => "json",
        "cached" => true,
        "lengthSeconds" => 19,
        "lengthText" => "0:19",
        "transcript" => %{
          "platform" => "youtube",
          "externalId" => "jNQXAC9IVRw",
          "lang" => "en",
          "origin" => "captions",
          "title" => "Me at the zoo",
          "channel" => "jawed",
          "durationSec" => 19,
          "segments" => [%{"text" => "All right", "start" => 1.2, "duration" => 2.0}]
        },
        "metadata" => nil,
        "extraField" => "kept"
      },
      extra
    )
  end
end
