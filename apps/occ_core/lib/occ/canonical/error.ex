# SPDX-FileCopyrightText: 2026 Open Communities Core contributors
# SPDX-License-Identifier: AGPL-3.0-or-later

defmodule OCC.Canonical.Error do
  @moduledoc """
  A value that has no canonical form under `OCC.Canonical`, or a JSON text that is not one.

  `reason` is one of:

  - `:non_integer_number`: a float; the subset has integers only;
  - `:integer_out_of_range`: an integer outside -(2^53 - 1) to 2^53 - 1;
  - `:invalid_utf8`: a string or key that is not valid UTF-8;
  - `:invalid_key`: a map key that is not a string;
  - `:unsupported_value`: anything else that is not JSON (atoms, tuples, structs);
  - `:invalid_json`: the text is not JSON;
  - `:duplicate_member`: an object in the text has the same member name twice;
  - `:not_canonical`: the text is JSON in the subset, but not in canonical form.

  `path` lists the member names and list indices from the root to the offending value (for an
  invalid member name, to the object holding it). The value itself, and a member name that is
  not valid UTF-8, are never included. Member names on the way are, so a caller that digests a
  map keyed by personal data should not log `path`. `Exception.message/1` gives only the reason
  and the depth.
  """

  @type reason ::
          :non_integer_number
          | :integer_out_of_range
          | :invalid_utf8
          | :invalid_key
          | :unsupported_value
          | :invalid_json
          | :duplicate_member
          | :not_canonical

  @type t :: %__MODULE__{reason: reason(), path: [String.t() | non_neg_integer()]}

  defexception [:reason, path: []]

  @impl true
  # The message gives the depth, not the path: member names come from the input.
  def message(%__MODULE__{reason: reason, path: []}),
    do: "no canonical JSON form: #{reason} at the root"

  def message(%__MODULE__{reason: reason, path: path}),
    do: "no canonical JSON form: #{reason} at depth #{length(path)}"
end
