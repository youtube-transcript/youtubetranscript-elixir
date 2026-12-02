defmodule YouTubeTranscriptNet.ClientTest do
  # Reads and writes environment variables, so not async.
  use ExUnit.Case, async: false

  alias YouTubeTranscriptNet.{Account, Error, Fake}

  setup do
    saved = {System.get_env("YTT_API_KEY"), System.get_env("YTT_BASE_URL")}
    System.delete_env("YTT_API_KEY")
    System.delete_env("YTT_BASE_URL")

    on_exit(fn ->
      restore("YTT_API_KEY", elem(saved, 0))
      restore("YTT_BASE_URL", elem(saved, 1))
    end)
  end

  defp restore(name, nil), do: System.delete_env(name)
  defp restore(name, value), do: System.put_env(name, value)

  test "without a key or YTT_API_KEY, new/1 returns API_KEY_REQUIRED" do
    assert {:error, %Error{code: "API_KEY_REQUIRED", status: 0}} = YouTubeTranscriptNet.new()
    assert {:error, %Error{code: "API_KEY_REQUIRED"}} = YouTubeTranscriptNet.new(api_key: "  ")
    assert_raise Error, ~r/No API key/, fn -> YouTubeTranscriptNet.new!() end
  end

  test "reads YTT_API_KEY and YTT_BASE_URL, and trims the trailing slash" do
    System.put_env("YTT_API_KEY", "ytt_env")
    System.put_env("YTT_BASE_URL", "http://127.0.0.1:3461//")
    client = YouTubeTranscriptNet.new!()
    assert client.api_key == "ytt_env"
    assert client.base_url == "http://127.0.0.1:3461"
  end

  test "explicit options win over the environment; the default base URL is production" do
    System.put_env("YTT_API_KEY", "ytt_env")
    client = YouTubeTranscriptNet.new!(api_key: "ytt_explicit")
    assert client.api_key == "ytt_explicit"
    assert client.base_url == "https://api.youtubetranscript.net"
    assert client.timeout == 60_000
    assert client.max_retries == 2
  end

  test "inspect never shows the key" do
    client = YouTubeTranscriptNet.new!(api_key: "ytt_secret")
    refute inspect(client) =~ "ytt_secret"
  end

  test "unknown options are rejected" do
    assert_raise ArgumentError, fn -> YouTubeTranscriptNet.new(api_key: "k", bogus: 1) end
  end

  test "every request carries the key, user agent and accept headers" do
    client = Fake.client([Fake.json(200, %{"credits" => %{"available" => 3}})])
    assert {:ok, %{"credits" => %{"available" => 3}}} = Account.usage(client)
    [call] = Fake.calls()
    assert call.method == :get
    assert call.url == "https://api.test/v1/usage"
    assert call.headers["authorization"] == "Bearer ytt_test"

    assert call.headers["user-agent"] ==
             "youtubetranscript-net-elixir/#{YouTubeTranscriptNet.version()}"

    assert call.headers["accept"] == "application/json"
    refute Map.has_key?(call.headers, "content-type")
    assert call.timeout == 60_000
  end
end
