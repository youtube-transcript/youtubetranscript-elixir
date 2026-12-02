defmodule YouTubeTranscriptNet.BatchesAccountTest do
  use ExUnit.Case, async: true

  alias YouTubeTranscriptNet.{Account, Batches, Error, Fake}

  test "create turns items into {url} objects and returns the batch" do
    client = Fake.client([Fake.json(201, %{"batch" => %{"id" => "b1", "status" => "queued"}})])

    assert {:ok, %{"id" => "b1"}} =
             Batches.create(client,
               items: ["https://youtu.be/a", "https://youtu.be/b"],
               language: "en",
               name: "Two"
             )

    [call] = Fake.calls()
    assert call.method == :post
    assert call.url == "https://api.test/v1/batch"
    refute Map.has_key?(call.headers, "idempotency-key")

    assert call.body == %{
             "items" => [%{"url" => "https://youtu.be/a"}, %{"url" => "https://youtu.be/b"}],
             "language" => "en",
             "name" => "Two"
           }
  end

  test "create needs exactly one source and sends nothing otherwise" do
    client = Fake.client([])

    assert {:error, %Error{code: "INVALID_REQUEST", status: 0}} =
             Batches.create(client, language: "en")

    assert {:error, %Error{code: "INVALID_REQUEST"}} =
             Batches.create(client,
               playlist: "https://www.youtube.com/playlist?list=PL1",
               channel: "@x"
             )

    assert Fake.calls() == []
  end

  test "create with a playlist or a channel" do
    client =
      Fake.client([
        Fake.json(200, %{"batch" => %{"id" => "p"}}),
        Fake.json(200, %{"batch" => %{"id" => "c"}})
      ])

    {:ok, _} = Batches.create(client, playlist: "PL1", limit: 50)
    {:ok, _} = Batches.create(client, channel: "@jawed")
    [p, c] = Fake.calls()
    assert p.body == %{"playlist" => "PL1", "limit" => 50}
    assert c.body == %{"channel" => "@jawed"}
  end

  test "get passes paging options" do
    client =
      Fake.client([
        Fake.json(200, %{"batch" => %{"id" => "b1"}, "items" => [], "nextPageToken" => "t2"})
      ])

    assert {:ok, %{"nextPageToken" => "t2"}} =
             Batches.get(client, "b1", max_results: 50, page_token: "t1")

    assert hd(Fake.calls()).url == "https://api.test/v1/batch/b1?maxResults=50&pageToken=t1"
  end

  test "wait polls until completed" do
    running = %{"batch" => %{"id" => "b1", "status" => "running"}, "items" => []}
    done = %{"batch" => %{"id" => "b1", "status" => "completed"}, "items" => [%{"id" => "i1"}]}
    client = Fake.client([Fake.json(200, running), Fake.json(200, running), Fake.json(200, done)])
    assert {:ok, ^done} = Batches.wait(client, "b1", poll_interval: 1_000)
    assert Fake.sleeps() == [1_000, 1_000]
  end

  test "wait returns a failed batch as a result, not an error" do
    failed = %{"batch" => %{"id" => "b1", "status" => "failed"}}
    client = Fake.client([Fake.json(200, failed)])
    assert {:ok, ^failed} = Batches.wait(client, "b1")
  end

  test "wait waits out a 429 and keeps polling" do
    done = %{"batch" => %{"status" => "completed"}}

    client =
      Fake.client(
        [Fake.api_error(429, "RATE_LIMITED", %{}, %{"retry-after" => "5"}), Fake.json(200, done)],
        max_retries: 0
      )

    assert {:ok, ^done} = Batches.wait(client, "b1")
    assert Fake.sleeps() == [5_000, 3_000]
  end

  test "wait gives up with TIMEOUT" do
    client = Fake.client([Fake.json(200, %{"batch" => %{"status" => "running"}})])

    assert {:error, %Error{code: "TIMEOUT", details: %{"batchId" => "b1"}}} =
             Batches.wait(client, "b1", timeout: 0)
  end

  test "export returns bytes; retry and delete" do
    zip = <<"PK", 3, 4, 0, 255>>

    client =
      Fake.client([
        Fake.raw(200, zip, %{"content-type" => "application/zip"}),
        Fake.json(200, %{"batch" => %{"id" => "b1"}, "retried" => 2, "credits" => 2}),
        Fake.json(200, %{"removed" => true})
      ])

    assert {:ok, ^zip} = Batches.export(client, "b1", files: "srt", timestamps: false)
    assert {:ok, %{"retried" => 2}} = Batches.retry(client, "b1")
    assert {:ok, %{"removed" => true}} = Batches.delete(client, "b1")

    [export, retry, delete] = Fake.calls()

    assert export.url ==
             "https://api.test/v1/batch/b1/export?format=zip&files=srt&timestamps=false"

    assert retry.method == :post
    assert retry.url == "https://api.test/v1/batch/b1/retry"
    assert delete.method == :delete
    assert delete.url == "https://api.test/v1/library/batches/b1"
  end

  test "usage" do
    client =
      Fake.client([Fake.json(200, %{"credits" => %{"balance" => 200, "available" => 203}})])

    assert {:ok, %{"credits" => %{"available" => 203}}} = Account.usage(client)
  end
end
