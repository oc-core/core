# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.CanonicalTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias OCC.Canonical
  alias OCC.Canonical.Error

  doctest OCC.Canonical

  @max_safe 9_007_199_254_740_991
  @vectors Path.expand("../fixtures/rfc8785", __DIR__)

  # Vectors whose input holds a number with a fraction or an exponent. The subset refuses
  # them; they are asserted as refused, never skipped.
  @float_inputs ~w(structures.json values.json)
  @float_outputs ~w(values.json)

  describe "RFC 8785 test vectors" do
    test "every vector file is covered" do
      assert File.ls!(Path.join(@vectors, "input")) |> Enum.sort() ==
               File.ls!(Path.join(@vectors, "outhex"))
               |> Enum.map(&String.replace_suffix(&1, ".txt", ".json"))
               |> Enum.sort()

      assert length(File.ls!(Path.join(@vectors, "input"))) == 6
    end

    for name <- ~w(arrays.json french.json structures.json unicode.json values.json weird.json) do
      @name name

      if name in @float_inputs do
        test "#{name}: input with a non-integer number is refused" do
          input = File.read!(Path.join([@vectors, "input", @name]))

          assert {:error, %Error{reason: :non_integer_number}} =
                   input |> Jason.decode!() |> Canonical.encode()
        end
      else
        test "#{name}: input canonicalises to the expected output" do
          input = File.read!(Path.join([@vectors, "input", @name]))
          expected = expected_output(@name)

          assert {:ok, ^expected} = input |> Jason.decode!() |> Canonical.encode()
        end
      end

      if name in @float_outputs do
        test "#{name}: expected output is refused by decode/1" do
          output = expected_output(@name)
          assert {:error, %Error{reason: :non_integer_number}} = Canonical.decode(output)
        end
      else
        test "#{name}: expected output is accepted as canonical and re-encodes to itself" do
          output = expected_output(@name)
          assert {:ok, value} = Canonical.decode(output)
          assert Canonical.encode!(value) == output
        end
      end
    end
  end

  describe "strings" do
    test "control characters use the short escapes or lowercase \\u00xx" do
      for byte <- 0x00..0x1F do
        expected =
          case byte do
            0x08 -> ~S("\b")
            0x09 -> ~S("\t")
            0x0A -> ~S("\n")
            0x0C -> ~S("\f")
            0x0D -> ~S("\r")
            _ -> ~s("\\u00#{Base.encode16(<<byte>>, case: :lower)}")
          end

        assert Canonical.encode!(<<byte>>) == expected
      end
    end

    test "quote and backslash are escaped; solidus, DEL, U+2028 and non-ASCII are not" do
      assert Canonical.encode!(~S(a"b\c)) == ~S("a\"b\\c")
      string = "/\x7F\u2028\u2029\u00E9\u{1F602}"
      assert Canonical.encode!(string) == ~s("#{string}")
    end

    test "invalid UTF-8 is refused, in values and in keys" do
      assert {:error, %Error{reason: :invalid_utf8, path: ["a"]}} =
               Canonical.encode(%{"a" => <<0xFF>>})

      assert {:error, %Error{reason: :invalid_utf8}} = Canonical.encode(%{<<0xC3>> => 1})
    end

    test "an invalid member name is not put in the error or its message" do
      key = <<"someone@example.org", 0xFF>>
      assert {:error, error} = Canonical.encode(%{"outer" => %{key => 1}})
      assert error.path == ["outer"]
      refute Exception.message(error) =~ "someone"
      refute Exception.message(error) =~ inspect(key)
    end
  end

  describe "numbers" do
    test "integers in the safe range are written in decimal" do
      assert Canonical.encode!([0, -1, @max_safe, -@max_safe]) ==
               "[0,-1,9007199254740991,-9007199254740991]"
    end

    test "integers outside the safe range are refused" do
      for int <- [@max_safe + 1, -@max_safe - 1, 10 ** 30] do
        assert {:error, %Error{reason: :integer_out_of_range}} = Canonical.encode(int)
      end
    end

    test "floats are refused, integral ones too, with the path to them" do
      assert {:error, %Error{reason: :non_integer_number, path: ["a", 1]}} =
               Canonical.encode(%{"a" => [1, 56.0]})

      for json <- ["1.0", "1e3", "-0.5", "2E-3", ~S({"x":[1,2.5]})] do
        assert {:error, %Error{reason: :non_integer_number}} = Canonical.decode(json)
      end
    end
  end

  describe "values outside JSON" do
    test "are refused" do
      for value <- [:atom, {1, 2}, %{a: 1}, %{1 => 2}, ~D[2026-12-09], self()] do
        assert {:error, %Error{reason: reason}} = Canonical.encode(value)
        assert reason in [:unsupported_value, :invalid_key]
      end
    end

    test "an improper list is refused with an error, not an exception" do
      assert {:error, %Error{reason: :unsupported_value, path: ["a"]}} =
               Canonical.encode(%{"a" => [1 | 2]})

      assert {:error, %Error{reason: :unsupported_value}} = Canonical.encode([1, 2 | :tail])
    end

    test "the error message names the reason and the path, not the value" do
      error = assert_raise Error, fn -> Canonical.encode!(%{"secret" => [0.25]}) end
      assert error.path == ["secret", 0]
      assert Exception.message(error) == "no canonical JSON form: non_integer_number at depth 2"
      refute Exception.message(error) =~ "secret"
      refute Exception.message(error) =~ "0.25"
    end
  end

  test "the Jason in use keeps duplicate members, so that parse/1 can refuse them" do
    assert {:ok, %Jason.OrderedObject{values: [{"a", 1}, {"a", 2}]}} =
             Jason.decode(~s({"a":1,"a":2}), objects: :ordered_objects)
  end

  describe "parse/1" do
    test "accepts any spelling of data in the subset" do
      assert Canonical.parse(~s({ "b" : [1, 2],\n "a" : "\\u0041" })) ==
               {:ok, %{"a" => "A", "b" => [1, 2]}}
    end

    test "refuses a duplicate member name, at any depth, whichever value comes first" do
      for json <- [~S({"a":1,"a":2}), ~S({"a":2,"a":1}), ~S({"x":[{"a":1,"b":0,"a":1}]})] do
        assert {:error, %Error{reason: :duplicate_member}} = Canonical.parse(json)
        assert {:error, %Error{reason: :duplicate_member}} = Canonical.decode(json)
      end

      assert {:error, %Error{path: ["x", 0]}} = Canonical.parse(~S({"x":[{"a":1,"a":1}]}))
    end

    test "refuses data outside the subset and text that is not JSON" do
      assert {:error, %Error{reason: :non_integer_number}} = Canonical.parse("[1, 2.0]")
      assert {:error, %Error{reason: :invalid_json}} = Canonical.parse("[1,")
    end
  end

  describe "decode/1" do
    test "refuses every non-canonical spelling" do
      for json <- [
            ~S({"b":1,"a":2}),
            ~S({"a": 1}),
            ~S({"a":1,"a":1}),
            ~S(["\u0041"]),
            ~S(["\/"]),
            "-0",
            "01",
            " 1",
            "1\n"
          ] do
        assert {:error, %Error{reason: reason}} = Canonical.decode(json)

        assert reason in [:not_canonical, :invalid_json, :duplicate_member],
               "accepted #{inspect(json)}"
      end
    end

    test "refuses text that is not JSON" do
      assert {:error, %Error{reason: :invalid_json}} = Canonical.decode("{")
      assert {:error, %Error{reason: :invalid_json}} = Canonical.decode(~S(["\ud800"]))
    end
  end

  test "keys are ordered by UTF-16 code units, not by code point" do
    # U+E000 is below U+1F600 as a code point, but U+1F600 is the surrogate pair D83D DE00,
    # and 0xD83D < 0xE000.
    assert Canonical.encode!(%{"\u{E000}" => 1, "\u{1F600}" => 2}) ==
             ~s({"\u{1F600}":2,"\u{E000}":1})
  end

  test "digests are SHA-256 of the canonical form" do
    assert {:ok, digest} = Canonical.digest(%{"a" => 1})
    assert digest == :crypto.hash(:sha256, ~S({"a":1}))
    assert {:ok, hex} = Canonical.hex_digest(%{"a" => 1})
    assert hex == Base.encode16(digest, case: :lower)
    assert {:error, %Error{}} = Canonical.hex_digest(1.5)
  end

  describe "properties" do
    property "determinism: the same value always gives the same bytes" do
      check all(value <- json_value()) do
        assert Canonical.encode!(value) == Canonical.encode!(value)
      end
    end

    property "members in any other order are refused by decode/1, and sorted by encode/1" do
      check all(keys <- uniq_list_of(key(), min_length: 2, max_length: 8), seed <- integer()) do
        :rand.seed(:exsss, seed)
        canonical = keys |> Map.new(&{&1, 0}) |> Canonical.encode!()

        shuffled =
          "{" <>
            Enum.map_join(Enum.shuffle(keys), ",", &(Canonical.encode!(&1) <> ":0")) <> "}"

        if shuffled == canonical do
          assert Canonical.decode(shuffled) == {:ok, Map.new(keys, &{&1, 0})}
        else
          assert {:error, %Error{reason: :not_canonical}} = Canonical.decode(shuffled)
        end
      end
    end

    property "any spelling of the same data gives the same canonical form" do
      check all(value <- json_value(), seed <- integer()) do
        :rand.seed(:exsss, seed)
        spelled = spell(value)
        assert spelled |> Jason.decode!() |> Canonical.encode!() == Canonical.encode!(value)
      end
    end

    property "idempotence: canonicalising canonical text changes nothing" do
      check all(value <- json_value()) do
        once = Canonical.encode!(value)
        assert once |> Jason.decode!() |> Canonical.encode!() == once
      end
    end

    property "round trip through a JSON decoder" do
      check all(value <- json_value()) do
        canonical = Canonical.encode!(value)
        assert Jason.decode!(canonical) == value
        assert Canonical.decode(canonical) == {:ok, value}
      end
    end

    property "a float anywhere is refused" do
      check all(
              value <- json_value(),
              float <- float(),
              path <- list_of(member_of([:list, :map]), max_length: 4)
            ) do
        poisoned =
          Enum.reduce(path, float, fn
            :list, inner -> [value, inner]
            :map, inner -> %{"k" => value, "z" => inner}
          end)

        assert {:error, %Error{reason: :non_integer_number}} = Canonical.encode(poisoned)
      end
    end

    property "an integer outside the safe range is refused" do
      check all(magnitude <- integer(1..1_000_000_000), sign <- member_of([1, -1])) do
        assert {:error, %Error{reason: :integer_out_of_range}} =
                 Canonical.encode(sign * (@max_safe + magnitude))
      end
    end

    property "keys are ordered by their UTF-16 code units" do
      check all(keys <- uniq_list_of(key(), min_length: 2, max_length: 8)) do
        map = Map.new(keys, &{&1, 0})
        {:ok, decoded_order} = map |> Canonical.encode!() |> ordered_keys()
        assert decoded_order == Enum.sort_by(keys, &utf16_units/1)
      end
    end
  end

  # Generators and helpers

  # The expected canonical bytes, stored upstream as whitespace-separated hexadecimal.
  defp expected_output(name) do
    Path.join([@vectors, "outhex", String.replace_suffix(name, ".json", ".txt")])
    |> File.read!()
    |> String.replace(~r/\s/, "")
    |> Base.decode16!(case: :mixed)
  end

  defp json_value do
    leaf =
      one_of([
        integer(-@max_safe..@max_safe),
        integer(-1000..1000),
        string(:utf8),
        boolean(),
        constant(nil)
      ])

    tree(leaf, fn child ->
      one_of([list_of(child, max_length: 5), map_of(key(), child, max_length: 5)])
    end)
  end

  # Keys that exercise the difference between code point and UTF-16 order: ASCII, the private
  # use area above the surrogates, and characters outside the Basic Multilingual Plane.
  defp key do
    one_of([
      string(:utf8, max_length: 4),
      string([?a..?z, 0xE000..0xE010, 0xFF00..0xFF10, 0x1F600..0x1F610], max_length: 4)
    ])
  end

  # Code units computed by hand, independently of :unicode.
  defp utf16_units(string) do
    string
    |> String.to_charlist()
    |> Enum.flat_map(fn
      cp when cp >= 0x10000 ->
        v = cp - 0x10000
        [0xD800 + Bitwise.bsr(v, 10), 0xDC00 + Bitwise.band(v, 0x3FF)]

      cp ->
        [cp]
    end)
  end

  # Reads the member names of a flat object in the order they appear in the text.
  defp ordered_keys(json) do
    Jason.decode(json, objects: :ordered_objects)
    |> case do
      {:ok, %Jason.OrderedObject{values: values}} -> {:ok, Enum.map(values, &elem(&1, 0))}
      other -> other
    end
  end

  # A non-canonical spelling of the same value: members in random order, whitespace around
  # tokens, and Jason's escaping of strings.
  defp spell(value) when is_map(value) do
    members =
      value
      |> Enum.shuffle()
      |> Enum.map_join(" ,\n ", fn {k, v} -> Jason.encode!(k) <> " : " <> spell(v) end)

    "{ " <> members <> " }"
  end

  defp spell(value) when is_list(value), do: "[ " <> Enum.map_join(value, " , ", &spell/1) <> " ]"
  defp spell(value), do: " " <> Jason.encode!(value, escape: :unicode_safe) <> " "
end
