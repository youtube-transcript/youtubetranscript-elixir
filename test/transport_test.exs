defmodule YouTubeTranscriptNet.TransportTest do
  # The default :httpc transport against a tiny local HTTP server.
  use ExUnit.Case, async: false

  alias YouTubeTranscriptNet.{Account, Batches, Error, Transcripts}

  defp serve(reply) do
    {:ok, listen} = :gen_tcp.listen(0, [:binary, active: false, reuseaddr: true])
    {:ok, port} = :inet.port(listen)
    test = self()

    spawn_link(fn ->
      {:ok, socket} = :gen_tcp.accept(listen)
      request = read_request(socket, "")
      send(test, {:request, request})

      case reply do
        :hang -> Process.sleep(:infinity)
        response -> :ok = :gen_tcp.send(socket, response)
      end

      :gen_tcp.close(socket)
    end)

    "http://127.0.0.1:#{port}"
  end

  defp read_request(socket, acc) do
    {:ok, data} = :gen_tcp.recv(socket, 0, 5_000)
    acc = acc <> data

    case String.split(acc, "\r\n\r\n", parts: 2) do
      [head, body] ->
        length =
          case Regex.run(~r/content-length:\s*(\d+)/i, head) do
            [_, n] -> String.to_integer(n)
            nil -> 0
          end

        if byte_size(body) >= length, do: acc, else: read_request(socket, acc)

      _ ->
        read_request(socket, acc)
    end
  end

  defp response(status, body, headers) do
    head = Enum.map_join(headers, "", fn {k, v} -> "#{k}: #{v}\r\n" end)

    "HTTP/1.1 #{status} X\r\n#{head}content-length: #{byte_size(body)}\r\nconnection: close\r\n\r\n#{body}"
  end

  test "sends headers and a JSON body, and reads status, headers and body" do
    base =
      serve(
        response(201, ~s({"batch":{"id":"b1"}}), [
          {"Content-Type", "application/json"},
          {"X-Request-Id", "r1"}
        ])
      )

    client = YouTubeTranscriptNet.new!(api_key: "ytt_k", base_url: base)

    assert {:ok, %{"id" => "b1"}} = Batches.create(client, items: ["https://youtu.be/a"])
    assert_received {:request, request}
    assert request =~ "POST /v1/batch HTTP/1.1"
    assert request =~ ~r/authorization: Bearer ytt_k/i
    assert request =~ ~r/user-agent: youtubetranscript-net-elixir\//i
    assert request =~ ~r/content-type: application\/json/i
    assert request =~ ~s({"items":[{"url":"https://youtu.be/a"}]})
  end

  test "an error answer keeps the request id" do
    base =
      serve(
        response(400, ~s({"error":{"code":"INVALID_VIDEO","message":"bad"}}), [
          {"Content-Type", "application/json"},
          {"X-Request-Id", "req_42"}
        ])
      )

    client = YouTubeTranscriptNet.new!(api_key: "k", base_url: base, max_retries: 0)

    assert {:error, %Error{code: "INVALID_VIDEO", status: 400, request_id: "req_42"}} =
             Transcripts.info(client, "x")
  end

  test "a server that never answers is a TIMEOUT" do
    base = serve(:hang)
    client = YouTubeTranscriptNet.new!(api_key: "k", base_url: base, timeout: 200, max_retries: 0)
    assert {:error, %Error{code: "TIMEOUT"}} = Account.usage(client)
  end

  test "a refused connection is a NETWORK_ERROR" do
    {:ok, listen} = :gen_tcp.listen(0, [])
    {:ok, port} = :inet.port(listen)
    :gen_tcp.close(listen)

    client =
      YouTubeTranscriptNet.new!(
        api_key: "k",
        base_url: "http://127.0.0.1:#{port}",
        max_retries: 0
      )

    assert {:error, %Error{code: "NETWORK_ERROR", retryable: true}} = Account.usage(client)
  end
end
