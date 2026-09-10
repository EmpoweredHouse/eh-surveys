defmodule Mix.Tasks.Spike.Report do
  @shortdoc "Prints what the optional package would carry forever"
  @moduledoc """
  Criterion 7's evidence, derived rather than typed.

  Two numbers a verdict needs and nobody should have to take on trust: how much
  code the verification path is, and exactly which of somebody else's functions
  it calls. The second is read out of the compiled modules, so it cannot drift
  from what the code does — a hand-kept list of dependencies is a list that is
  wrong by the second commit.

  It separates the path a package would ship from the scaffolding a spike needs
  and a package would not, because a cost report that counted its own test
  helpers would be arguing for the wrong verdict.
  """
  use Mix.Task

  @path ~w(
    lib/spike/der.ex
    lib/spike/rfc3161.ex
    lib/spike/rfc3161/request.ex
    lib/spike/rfc3161/token.ex
    lib/spike/rfc3161/verify.ex
    lib/spike/certificate.ex
    lib/spike/archive.ex
  )

  @scaffolding ~w(lib/spike/record.ex)

  # The applications that arrive with the runtime. `:elixir` and `:mix` are on
  # the list because they are the language, not a dependency — but they are
  # *on* it rather than filtered out earlier, because the whole claim this task
  # makes is about what is **not** here, and a filter that silently dropped
  # anything it did not recognise would drop the evidence along with the noise.
  @runtime [
    :crypto,
    :public_key,
    :asn1,
    :stdlib,
    :kernel,
    :inets,
    :ssl,
    :erts,
    :elixir,
    :mix,
    :ex_unit,
    :logger,
    :compiler
  ]

  # The ones worth itemising. The rest of the runtime is the standard library
  # and says nothing about cost.
  @itemised [:crypto, :public_key, :asn1, :inets, :ssl]

  @impl Mix.Task
  def run(_args) do
    Mix.Task.run("compile")

    IO.puts("\n== what an optional package would carry ==\n")
    report(@path)

    IO.puts("\n== scaffolding a spike needs and a package would not ==\n")
    report(@scaffolding)

    IO.puts("\n== every function the path calls outside itself ==\n")

    {itemised, rest} =
      Enum.split_with(calls(), fn {module, _, _} -> application(module) in @itemised end)

    {standard, elsewhere} =
      Enum.split_with(rest, fn {module, _, _} -> application(module) in @runtime end)

    itemised
    |> Enum.group_by(fn {module, _, _} -> module end)
    |> Enum.sort()
    |> Enum.each(fn {module, mfas} ->
      names =
        mfas
        |> Enum.map(fn {_, function, arity} -> "#{function}/#{arity}" end)
        |> Enum.uniq()
        |> Enum.sort()
        |> Enum.join(", ")

      IO.puts("  #{String.pad_trailing(to_string(module), 12)} #{names}")
    end)

    modules = standard |> Enum.map(fn {module, _, _} -> module end) |> Enum.uniq() |> length()

    IO.puts(
      "\n  the language and its standard library: " <>
        "#{length(standard)} functions across #{modules} modules, not itemised"
    )

    IO.puts("\n  from anywhere else: #{describe(elsewhere)}")

    IO.puts("""

    == and what is not in that list ==

      No CMS decoder, because `public_key` documents none and an undocumented
      one is not something a decades-long promise can rest on. No `asn1`
      runtime, because no module was generated. No socket, no CRL fetch, no
      OCSP responder, no operating-system trust store. No package from hex —
      and the line above derives that rather than asserting it.
    """)
  end

  defp report(paths) do
    {rows, {lines, code}} =
      Enum.map_reduce(paths, {0, 0}, fn path, {lines, code} ->
        {all, prose} = measure(path)
        {{path, all, all - prose}, {lines + all, code + all - prose}}
      end)

    for {path, all, code} <- rows do
      IO.puts(
        "  #{String.pad_trailing(path, 32)} #{String.pad_leading(to_string(all), 5)} lines," <>
          " #{String.pad_leading(to_string(code), 5)} of them code"
      )
    end

    IO.puts(
      "  #{String.pad_trailing("total", 32)} #{String.pad_leading(to_string(lines), 5)} lines," <>
        " #{String.pad_leading(to_string(code), 5)} of them code"
    )
  end

  # Blank lines, `#` comments and everything inside a `"""` heredoc count as
  # prose. Crude, and stated to be crude: the number is here to bound an
  # argument, not to be audited.
  defp measure(path) do
    path
    |> File.read!()
    |> String.split("\n")
    |> Enum.reduce({0, 0, false}, fn line, {all, prose, in_heredoc} ->
      trimmed = String.trim(line)
      delimiters = trimmed |> String.split(~S(""")) |> length() |> Kernel.-(1)
      closes = in_heredoc and rem(delimiters, 2) == 1
      opens = not in_heredoc and rem(delimiters, 2) == 1

      cond do
        in_heredoc ->
          {all + 1, prose + 1, not closes}

        trimmed == "" or String.starts_with?(trimmed, "#") ->
          {all + 1, prose + 1, false}

        opens ->
          {all + 1, prose + 1, true}

        String.starts_with?(trimmed, ["@doc ", "@moduledoc ", "@shortdoc "]) ->
          {all + 1, prose + 1, false}

        true ->
          {all + 1, prose, false}
      end
    end)
    |> then(fn {all, prose, _} -> {all, prose} end)
  end

  defp calls do
    :m29_spike
    |> Application.spec(:modules)
    |> Enum.reject(&scaffolding?/1)
    |> Enum.flat_map(fn module ->
      case :beam_lib.chunks(:code.which(module), [:imports]) do
        {:ok, {^module, [imports: imports]}} -> imports
        _ -> []
      end
    end)
    |> Enum.reject(fn {module, _function, _arity} ->
      module in [:erlang, Kernel] or ours?(module)
    end)
    |> Enum.uniq()
  end

  defp describe([]), do: "none, which is the finding"

  defp describe(mfas) do
    names =
      mfas
      |> Enum.map(fn {module, function, arity} -> "#{inspect(module)}.#{function}/#{arity}" end)
      |> Enum.uniq()
      |> Enum.sort()
      |> Enum.join(", ")

    "#{names} — a dependency this spike was not supposed to have"
  end

  # `Spike.Record` builds a record for a test, `Spike.Fixtures` loads fixtures,
  # and these tasks are the spike's own reporting. None of them is the path.
  defp scaffolding?(module) do
    module in [Spike.Record, Spike.Fixtures] or
      String.starts_with?(Atom.to_string(module), "Elixir.Mix.Tasks.Spike")
  end

  defp ours?(module),
    do: String.starts_with?(Atom.to_string(module), ["Elixir.Spike", "Elixir.EhSurveys"])

  # Which application a module belongs to, asked of the module rather than
  # inferred from where its file sits. An earlier version matched paths against
  # `:code.lib_dir/1` and reported `String.Chars` as a foreign dependency,
  # because `mix compile` consolidates protocols into the *project's* build
  # directory — so the path says `m29_spike` and the module is Elixir's. A
  # report whose job is to say what is not here has to be right about what is.
  defp application(module), do: Application.get_application(module)
end
