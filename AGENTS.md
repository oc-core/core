This is a web application written using the Phoenix web framework.

## Open Communities Core rules

These rules come from the specifications in `docs/specs/` and the decisions in `docs/adr/`.
Where they and the generic guidelines further down disagree, these win.

- **Boundaries (ADR 0001).** Domain contexts live in `apps/occ_core`; a context calls another
  context's public functions and never its schemas. The product interface is the JSON API;
  LiveView is used only for admin tooling, so the LiveView rules below apply only there. A
  protocol adapter (for example ActivityPub) is its own umbrella application, and `occ_core`
  never depends on it.
- **Explicit acting party.** Every domain function takes the account (or the account acting for
  an organisation) that acts, and checks the right inside the domain function, not in a plug or
  controller (MADR 0012, proposed).
- **Rights come only from the community's governance policy** (governance policy §5.1). The node
  operator has no right in a community; mix tasks manage accounts and tokens, never communities.
- **One scope per community.** Data that belongs to a community is read and written only through
  the module that scopes queries by community identifier. Never call `Repo` on those schemas
  anywhere else (test plan N01).
- **Not found is not found.** A community that does not exist, a private one and one the caller
  is not a member of get the same status and the same body; so do all the ways an invitation or a
  token can be unusable (privacy modes §5.1).
- **Private stays private.** No federation code path can see a private community: no actor, no
  discovery entry, no outbound request (privacy modes §5.1, §5.2).
- **The governance log is append-only** (governance policy §10). The database refuses updates
  and deletes; an entry is written in the same transaction as the change it records; members are
  named only by reference.
- **Secrets.** Tokens and keys come from `:crypto.strong_rand_bytes/1`, are stored hashed or
  encrypted, are compared in constant time, and never appear in logs, errors, URLs, `inspect`
  output or job arguments.
- **No personal data** in logs, error messages or URLs; tests use synthetic data only.
- **Licensing.** Every new source file starts with <!-- REUSE-IgnoreStart -->
  `# SPDX-FileCopyrightText: 2026 Open Communities Core contributors` and
  `# SPDX-License-Identifier: AGPL-3.0-or-later`<!-- REUSE-IgnoreEnd -->; the repository passes `reuse lint`. A new
  dependency is recorded in `docs/third-party.md` with a licence compatible with
  AGPL-3.0-or-later before it is added.
- **Tests name what they prove.** A test for a case of `docs/test-plan.md` carries its identifier:
  `@tag test_plan: "N01"`.
- **Checks.** `mix precommit` formats and unlocks unused dependencies, so it changes files. To
  check without changing anything, run what CI runs: `mix deps.unlock --check-unused`,
  `mix format --check-formatted`, `mix compile --warnings-as-errors`, `mix credo --strict`,
  `mix sobelow --root apps/occ_core_web --exit`, `mix deps.audit`, `mix test`.
- **Commits** are signed off (`git commit -s`) and follow `CONTRIBUTING.md`, including its policy
  on AI assistance.

## Project guidelines

- Use `mix precommit` alias when you are done with all changes and fix any pending issues
- Use the already included and available `:req` (`Req`) library for HTTP requests, **avoid** `:httpoison`, `:tesla`, and `:httpc`. Req is included by default and is the preferred HTTP client for Phoenix apps

### Phoenix v1.8 guidelines

The LiveView, layout and form-component rules in this section apply only to admin tooling.

- **Always** begin your LiveView templates with `<Layouts.app flash={@flash} ...>` which wraps all inner content
- The `MyAppWeb.Layouts` module is aliased in the `my_app_web.ex` file, so you can use it without needing to alias it again
- Anytime you run into errors with no `current_scope` assign:
  - You failed to follow the Authenticated Routes guidelines, or you failed to pass `current_scope` to `<Layouts.app>`
  - **Always** fix the `current_scope` error by moving your routes to the proper `live_session` and ensure you pass `current_scope` as needed
- Phoenix v1.8 moved the `<.flash_group>` component to the `Layouts` module. You are **forbidden** from calling `<.flash_group>` outside of the `layouts.ex` module
- Out of the box, `core_components.ex` imports an `<.icon name="hero-x-mark" class="w-5 h-5"/>` component for hero icons. **Always** use the `<.icon>` component for icons, **never** use `Heroicons` modules or similar
- **Always** use the imported `<.input>` component for form inputs from `core_components.ex` when available. `<.input>` is imported and using it will save steps and prevent errors
- If you override the default input classes (`<.input class="myclass px-2 py-1 rounded-lg">)`) class with your own values, no default classes are inherited, so your
custom classes must fully style the input


<!-- usage-rules-start -->

<!-- phoenix:elixir-start -->
## Elixir guidelines

- Elixir lists **do not support index based access via the access syntax**

  **Never do this (invalid)**:

      i = 0
      mylist = ["blue", "green"]
      mylist[i]

  Instead, **always** use `Enum.at`, pattern matching, or `List` for index based list access, ie:

      i = 0
      mylist = ["blue", "green"]
      Enum.at(mylist, i)

- Elixir variables are immutable, but can be rebound, so for block expressions like `if`, `case`, `cond`, etc
  you *must* bind the result of the expression to a variable if you want to use it and you CANNOT rebind the result inside the expression, ie:

      # INVALID: we are rebinding inside the `if` and the result never gets assigned
      if connected?(socket) do
        socket = assign(socket, :val, val)
      end

      # VALID: we rebind the result of the `if` to a new variable
      socket =
        if connected?(socket) do
          assign(socket, :val, val)
        end

- **Never** nest multiple modules in the same file as it can cause cyclic dependencies and compilation errors
- **Never** use map access syntax (`changeset[:field]`) on structs as they do not implement the Access behaviour by default. For regular structs, you **must** access the fields directly, such as `my_struct.field` or use higher level APIs that are available on the struct if they exist, `Ecto.Changeset.get_field/2` for changesets
- Elixir's standard library has everything necessary for date and time manipulation. Familiarize yourself with the common `Time`, `Date`, `DateTime`, and `Calendar` interfaces by accessing their documentation as necessary. **Never** install additional dependencies unless asked or for date/time parsing (which you can use the `date_time_parser` package)
- Don't use `String.to_atom/1` on user input (memory leak risk)
- Predicate function names should not start with `is_` and should end in a question mark. Names like `is_thing` should be reserved for guards
- Elixir's builtin OTP primitives like `DynamicSupervisor` and `Registry`, require names in the child spec, such as `{DynamicSupervisor, name: MyApp.MyDynamicSup}`, then you can use `DynamicSupervisor.start_child(MyApp.MyDynamicSup, child_spec)`
- Use `Task.async_stream(collection, callback, options)` for concurrent enumeration with back-pressure. The majority of times you will want to pass `timeout: :infinity` as option

## Mix guidelines

- Read the docs and options before using tasks (by using `mix help task_name`)
- To debug test failures, run tests in a specific file with `mix test test/my_test.exs` or run all previously failed tests with `mix test --failed`
- `mix deps.clean --all` is **almost never needed**. **Avoid** using it unless you have good reason

## Test guidelines

- **Always use `start_supervised!/1`** to start processes in tests as it guarantees cleanup between tests
- **Avoid** `Process.sleep/1` and `Process.alive?/1` in tests
  - Instead of sleeping to wait for a process to finish, **always** use `Process.monitor/1` and assert on the DOWN message:

      ref = Process.monitor(pid)
      assert_receive {:DOWN, ^ref, :process, ^pid, :normal}

   - Instead of sleeping to synchronize before the next call, **always** use `_ = :sys.get_state/1` to ensure the process has handled prior messages
<!-- phoenix:elixir-end -->

<!-- phoenix:phoenix-start -->
## Phoenix guidelines

- Remember Phoenix router `scope` blocks include an optional alias which is prefixed for all routes within the scope. **Always** be mindful of this when creating routes within a scope to avoid duplicate module prefixes.

- You **never** need to create your own `alias` for route definitions! The `scope` provides the alias, ie:

      scope "/admin", AppWeb.Admin do
        pipe_through :browser

        live "/users", UserLive, :index
      end

  the UserLive route would point to the `AppWeb.Admin.UserLive` module

- `Phoenix.View` no longer is needed or included with Phoenix, don't use it
<!-- phoenix:phoenix-end -->

<!-- phoenix:ecto-start -->
## Ecto Guidelines

- **Always** preload Ecto associations in queries when they'll be accessed in templates, ie a message that needs to reference the `message.user.email`
- Remember `import Ecto.Query` and other supporting modules when you write `seeds.exs`
- `Ecto.Schema` fields always use the `:string` type, even for `:text`, columns, ie: `field :name, :string`
- `Ecto.Changeset.validate_number/2` **DOES NOT SUPPORT the `:allow_nil` option**. By default, Ecto validations only run if a change for the given field exists and the change value is not nil, so such as option is never needed
- You **must** use `Ecto.Changeset.get_field(changeset, :field)` to access changeset fields
- Fields which are set programmatically, such as `user_id`, must not be listed in `cast` calls or similar for security purposes. Instead they must be explicitly set when creating the struct
- **Always** invoke `mix ecto.gen.migration migration_name_using_underscores` when generating migration files, so the correct timestamp and conventions are applied
<!-- phoenix:ecto-end -->

<!-- usage-rules-end -->