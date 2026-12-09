# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.CanonicalSpecExamplesTest do
  @moduledoc """
  Part d of the conformance groups (test plan §6): the digest of a published example is the
  SHA-256 of its RFC 8785 canonical form, and a second implementation computes the same value.

  The expected digests below were computed with a separate implementation in JavaScript, where
  RFC 8785 is `JSON.stringify` with object members sorted by the default string order (UTF-16
  code units):

      const jcs = v => v === null || typeof v !== "object" ? JSON.stringify(v)
        : Array.isArray(v) ? "[" + v.map(jcs).join(",") + "]"
        : "{" + Object.keys(v).sort().map(k => JSON.stringify(k) + ":" + jcs(v[k])).join(",") + "}";

  The digests the examples quote of each other (log chain, log head, policy in force, adapter
  declaration, outgoing policy) are checked as well.
  """

  use ExUnit.Case, async: true

  alias OCC.Canonical

  @examples Path.expand("../../../../docs/specs/examples", __DIR__)

  @independent %{
    "governance-policy-individual.json" =>
      "187aff10d7237bfc72fce65e99f70371725dad4e41ba514ad2d111b65f12f57f",
    "governance-policy-shared.json" =>
      "6365b5ffb256732f3c0d182b1b518dbb7b91ac0c485368fb02da806df56e7093",
    "governance-policy-transitional.json" =>
      "78c53093be7784d0f87b730aa81cd3d5a7316d90e99b30110a541dc8dc4d8bf6",
    "privacy-setting-private.json" =>
      "99bb86532733021fe1f5d9b23ca8e10b27c861bdf7e6397b1e5ea25dcff57b9e",
    "privacy-setting-discoverable.json" =>
      "e5ae076b39eadf6d67e8906015009b6d51c1e5a93818e24339e74ff127a682d0",
    "privacy-setting-federated.json" =>
      "04792fb6cd68fc476c7609c8b394e9153e7179ec6055ecabca3e221651f66cb8",
    "capability-declaration-activitypub.json" =>
      "b25fe174809eaa9ca54f20157563dd8bd50d266d5ab7b10f3880e1d37f3fe269",
    "capability-declaration-archive.json" =>
      "dcd4d360f038b1609bd266392c4550f0d86cb9ad51f355ce967cb7babc6e4d53",
    "capability-declaration-import.json" =>
      "c4dde6b31ef20c4ddb446d26dca95b88425608df81686330bd97c24df64ef1a7",
    "preflight-report-partial.json" =>
      "34e9d18e0a8acd081a0cdb1aac24a1f5ed8f9ddd489d37b9866716ee4ebdaf33"
  }

  @log_digests [
    "5d6a337609609f4ff81644b62d207b745833a7a0555eb4af614bc75b1f69d514",
    "b813fb483b5f4e2fb9da8cd8f0c4b6cdd823f8a2fa0fc7aff4ec5e07884a1b8f",
    "78b6f2d1c8146be4d4822dd71e1e92d6a9c2821dcd5d0b9aaae8e08a01494188",
    "f718fbca09c869d5919f4c41035d837d6d9f81f0b884f9d7521908074c7c51c0",
    "9a4fc13ae11a39e9ed3434eba8c795d7eaac32a52c84d55bd04e4f4e97fa4ada",
    "8ee291155f2a27a95bbb8feb181a9c0d4cdc1e8e14d08e6b6fd5c2c9e286c606"
  ]

  defp digest_of(path), do: path |> read() |> Canonical.hex_digest() |> elem(1)
  defp read(path), do: Path.join(@examples, path) |> File.read!() |> parse!()

  defp parse!(json) do
    {:ok, value} = Canonical.parse(json)
    value
  end

  test "every top-level example has an independent digest" do
    files = @examples |> File.ls!() |> Enum.filter(&String.ends_with?(&1, ".json"))
    assert Enum.sort(files) == @independent |> Map.keys() |> Enum.sort()
  end

  for {prefix, group} <- [
        {"governance-policy-", "CG-GP"},
        {"privacy-setting-", "CG-PM"},
        {"capability-declaration-", "CG-AC"},
        {"preflight-report-", "CG-AC"}
      ],
      {file, expected} <- @independent,
      String.starts_with?(file, prefix) do
    @file_name file
    @expected expected

    @tag test_plan: group
    test "part d: #{file} has the independently computed digest" do
      assert digest_of(@file_name) == @expected
    end
  end

  describe "community archive sample (part d)" do
    @describetag test_plan: "CG-CA"

    setup do
      entries =
        Path.join(@examples, "community-archive/structure/governance-log.jsonl")
        |> File.read!()
        |> String.split("\n", trim: true)
        |> Enum.map(&parse!/1)

      %{entries: entries}
    end

    test "each log entry has the independently computed digest", %{entries: entries} do
      assert Enum.map(entries, &(&1 |> Canonical.hex_digest() |> elem(1))) == @log_digests
    end

    test "prev chains the entries and the manifest head is the last digest", %{entries: entries} do
      prevs = Enum.map(entries, & &1["prev"])
      assert prevs == [String.duplicate("0", 64) | Enum.drop(@log_digests, -1)]

      manifest = read("community-archive/structure/manifest.json")
      assert manifest["log"]["head"] == List.last(@log_digests)
      assert manifest["log"]["entries"] == length(entries)
    end

    test "the policy digest in the log is the digest of the archived policy", %{entries: entries} do
      policy_digest = digest_of("community-archive/structure/policy.json")
      assert policy_digest == @independent["governance-policy-individual.json"]
      assert Enum.all?(entries, &(&1["policy"] == policy_digest))
    end
  end

  @tag test_plan: "CG-GP"
  test "part d: the transitional policy names the individual policy as the one it replaces" do
    assert read("governance-policy-transitional.json")["transition"]["from"] ==
             digest_of("governance-policy-individual.json")
  end

  @tag test_plan: "CG-AC"
  test "part d: the pre-flight report refers to the archive declaration by its digest" do
    report = read("preflight-report-partial.json")
    declaration = digest_of("capability-declaration-archive.json")
    assert report["source"]["declaration"] == declaration
    assert report["destination"]["declaration"] == declaration
  end
end
