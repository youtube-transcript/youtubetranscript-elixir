defmodule YouTubeTranscriptNet.ErrorsTest do
  use ExUnit.Case, async: true

  alias YouTubeTranscriptNet.{Account, Batches, Error, Fake, Transcripts}

  test "maps the server's error envelope" do
    client =
      Fake.client([
        Fake.api_error(400, "LANGUAGE_NOT_AVAILABLE", %{"availableLanguages" => ["en"]}, %{
          "x-request-id" => "req_9"
        })
      ])

    assert {:error, %Error{} = e} = Transcripts.info(client, "jNQXAC9IVRw")
    assert e.code == "LANGUAGE_NOT_AVAILABLE"
    assert e.status == 400
    assert e.message == "LANGUAGE_NOT_AVAILABLE message"
    assert e.request_id == "req_9"
    assert e.details["availableLanguages"] == ["en"]
    refute e.retryable
  end

  test "a non-JSON answer becomes HTTP_<status>" do
    client = Fake.client([Fake.raw(418, "<html>teapot</html>")])
    assert {:error, %Error{code: "HTTP_418", status: 418, details: nil}} = Account.usage(client)
  end

  test "a 2xx answer that is not JSON is INVALID_RESPONSE" do
    client = Fake.client([Fake.raw(200, "not json", %{"x-request-id" => "r"})])

    assert {:error, %Error{code: "INVALID_RESPONSE", status: 200, request_id: "r"}} =
             Account.usage(client)
  end

  test "timeouts and network failures" do
    client = Fake.client([{:error, :timeout}, {:error, :econnrefused}], max_retries: 0)
    assert {:error, %Error{code: "TIMEOUT", status: 0, retryable: false}} = Account.usage(client)

    assert {:error, %Error{code: "NETWORK_ERROR", status: 0, retryable: true}} =
             Account.usage(client)
  end

  test "retryable: 429, 5xx and network errors" do
    assert Error.retryable?(Error.new("m", "RATE_LIMITED", status: 429))
    assert Error.retryable?(Error.new("m", "HTTP_503", status: 503))
    assert Error.retryable?(Error.new("m", "NETWORK_ERROR"))
    refute Error.retryable?(Error.new("m", "INVALID_VIDEO", status: 400))
    refute Error.retryable?(Error.new("m", "TIMEOUT"))
  end

  describe "automatic retries" do
    test "GET is retried on 5xx with backoff, then succeeds" do
      client =
        Fake.client([
          Fake.raw(502, "bad gateway"),
          Fake.api_error(503, "UNAVAILABLE"),
          Fake.json(200, %{})
        ])

      assert {:ok, %{}} = Account.usage(client)
      assert length(Fake.calls()) == 3
      [first, second] = Fake.sleeps()
      assert first in 500..750
      assert second in 1000..1250
    end

    test "Retry-After is honoured and capped at 60 seconds" do
      client =
        Fake.client([
          Fake.api_error(429, "RATE_LIMITED", %{}, %{"retry-after" => "3"}),
          Fake.api_error(429, "RATE_LIMITED", %{}, %{"retry-after" => "600"}),
          Fake.json(200, %{})
        ])

      assert {:ok, _} = Account.usage(client)
      assert Fake.sleeps() == [3000, 60_000]
    end

    test "gives up after max_retries and returns the last error" do
      client = Fake.client(List.duplicate(Fake.api_error(500, "INTERNAL"), 3))
      assert {:error, %Error{code: "INTERNAL", status: 500}} = Account.usage(client)
      assert length(Fake.calls()) == 3
    end

    test "max_retries: 0 disables retries" do
      client = Fake.client([Fake.api_error(500, "INTERNAL")], max_retries: 0)
      assert {:error, %Error{code: "INTERNAL"}} = Account.usage(client)
      assert Fake.sleeps() == []
    end

    test "a 4xx is never retried" do
      client = Fake.client([Fake.api_error(400, "INVALID_VIDEO")])
      assert {:error, %Error{code: "INVALID_VIDEO"}} = Transcripts.info(client, "x")
      assert length(Fake.calls()) == 1
    end

    test "POST /v1/transcript is retried with the same Idempotency-Key" do
      client = Fake.client([{:error, :closed}, Fake.json(200, Fake.success())])
      assert {:ok, _} = Transcripts.get(client, "jNQXAC9IVRw")
      [first, second] = Fake.calls()

      assert first.headers["idempotency-key"] =~
               ~r/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/

      assert first.headers["idempotency-key"] == second.headers["idempotency-key"]
    end

    test "each transcript call uses a new Idempotency-Key" do
      client = Fake.client([Fake.json(200, Fake.success()), Fake.json(200, Fake.success())])
      {:ok, _} = Transcripts.submit(client, "a")
      {:ok, _} = Transcripts.submit(client, "b")
      [a, b] = Fake.calls()
      assert a.headers["idempotency-key"] != b.headers["idempotency-key"]
    end

    test "POST /v1/batch and /retry are never retried" do
      client =
        Fake.client([Fake.api_error(503, "UNAVAILABLE"), Fake.api_error(503, "UNAVAILABLE")])

      assert {:error, %Error{status: 503}} = Batches.create(client, items: ["a"])
      assert {:error, %Error{status: 503}} = Batches.retry(client, "b1")
      assert length(Fake.calls()) == 2
      assert Fake.sleeps() == []
    end
  end
end
