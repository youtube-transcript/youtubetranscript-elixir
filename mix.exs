defmodule YouTubeTranscriptNet.MixProject do
  use Mix.Project

  @version "0.1.1"
  @source_url "https://github.com/youtube-transcript/youtubetranscript-elixir"

  def project do
    [
      app: :youtubetranscript_net,
      version: @version,
      elixir: "~> 1.18",
      start_permanent: Mix.env() == :prod,
      deps: deps(),
      description:
        "Elixir client for the YouTubeTranscript.net API: YouTube transcripts with timestamps, " <>
          "TXT/SRT/VTT downloads and bulk playlist and channel batches.",
      package: package(),
      docs: docs(),
      name: "youtubetranscript_net",
      source_url: @source_url,
      homepage_url: "https://youtubetranscript.net/api"
    ]
  end

  def application do
    [extra_applications: [:logger, :inets, :ssl, :public_key, :crypto]]
  end

  defp deps do
    [{:ex_doc, "~> 0.40", only: :dev, runtime: false}]
  end

  defp package do
    [
      licenses: ["MIT"],
      links: %{
        "GitHub" => @source_url,
        "API docs" => "https://youtubetranscript.net/api"
      },
      files: ~w(lib mix.exs README.md LICENSE .formatter.exs)
    ]
  end

  defp docs do
    [main: "readme", extras: ["README.md"], source_ref: "v#{@version}"]
  end
end
