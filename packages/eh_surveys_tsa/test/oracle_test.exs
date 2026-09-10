defmodule EhSurveys.Tsa.OracleTest do
  @moduledoc """
  Nothing undocumented is load-bearing, asserted rather than reported.

  ADR 0030's criterion 7 was answered once, by a spike, with a number and a
  claim. A package undertaking to verify a record for as long as the record is
  kept needs the claim asserted on every commit, and there are two halves to
  it. The hand-written reader agrees with OTP's own CMS decoder about the bytes
  that matter — which is what makes an undocumented module worth having as an
  **oracle**. And the decoder it agrees with is reached from **here and nowhere
  else**, asserted over the compiled call graph.

  `scripts/tsa.sh` is the other half of criterion 7 as a gate: that this
  package declares no hex runtime dependency at all.

  ## The oracle is not present on every supported release

  Which is the argument, arriving as a fact rather than as a worry.
  `CryptographicMessageSyntax-2009` is in `public_key/ebin` on OTP 28 and
  **absent on OTP 27**, so the comparison below runs on one of the two
  releases this repository builds against and the verification path has to work
  on both. ADR 0030 said a decades-long promise cannot rest on a module name in
  somebody else's release that no document obliges them to keep; it turned out
  not to need a decade — it needed one job in CI.

  So the comparison is conditional, and the condition is **asserted rather than
  assumed**: `oracle_test/0` reports which situation this release is in, and
  the two tests below it hold either way. A conditional test that silently
  became a no-op would be `M29`'s coverage lesson repeating, and the assertion
  that the module is genuinely absent is what stops it.
  """
  use ExUnit.Case, async: true

  alias EhSurveys.Tsa.Fixtures

  # OTP's CMS module, which `public_key` ships compiled on some releases and
  # does not document on any. Named once, in a test, on purpose: an oracle is
  # the honest use of an undocumented module.
  @oracle :"CryptographicMessageSyntax-2009"

  # `SignerInfo ::= SEQUENCE { version, sid, digestAlgorithm, signedAttrs,
  # signatureAlgorithm, signature, unsignedAttrs }`, as the generated record
  # orders them.
  @signer_signature 6

  # Through `apply/3`, because a test that is *excluded* is still **compiled**:
  # naming the function directly makes the compiler warn that the module is not
  # available on a release that does not ship it, and this package's gates make
  # a warning an error. The exclusion below decides whether the call happens;
  # this decides whether mentioning it costs anything.
  defp decode(der), do: apply(@oracle, :decode, [:ContentInfo, der])

  # Available on OTP 28 and not on OTP 27, which is the finding. Decided at
  # compile time, because the module either ships with the release the test is
  # compiled and run on or it does not — and asked through
  # `Code.ensure_loaded?/1` rather than by catching an `UndefinedFunctionError`,
  # so that a genuine defect inside the module stays a failure.
  @oracle? Code.ensure_loaded?(:"CryptographicMessageSyntax-2009")

  describe "whether OTP ships a CMS decoder at all" do
    test "it is present or it is absent, and either way the reader is ours" do
      # The assertion that keeps the comparison below honest. Where the oracle
      # is absent the comparison does not exist, and a test suite that quietly
      # stopped comparing would be `M29`'s coverage lesson repeating — so this
      # names which situation the release is in, and fails if the compile-time
      # answer and the runtime one have come apart.
      assert @oracle? == Code.ensure_loaded?(@oracle)

      if @oracle? do
        assert function_exported?(@oracle, :decode, 2)
      end

      # And in both situations the same eight checks reach a verdict, from the
      # reader this package owns.
      assert {:ok, _verdict} =
               EhSurveys.Tsa.Verify.verify(
                 Fixtures.token("live"),
                 Fixtures.payload_digest(),
                 Fixtures.archive()
               )
    end
  end

  describe "the reader agrees with OTP's own decoder" do
    @describetag oracle: @oracle?

    for name <- ~w(live stale bare stamp1 stamp2) do
      test "#{name}: the encapsulated TSTInfo bytes are the same bytes" do
        der = Fixtures.read("#{unquote(name)}.tst")
        ours = Fixtures.token(unquote(name))

        assert {:ok, {:ContentInfo, content_type, signed_data}} = decode(der)

        assert content_type == {1, 2, 840, 113_549, 1, 7, 2}

        {:EncapsulatedContentInfo, e_content_type, e_content} = elem(signed_data, 3)
        assert e_content_type == {1, 2, 840, 113_549, 1, 9, 16, 1, 4}

        # The one that matters: the `message-digest` attribute is a hash of
        # exactly these octets, so a reader that disagreed here would verify
        # signatures over something else.
        assert ours.encapsulated == e_content
      end

      test "#{name}: the signature and the certificate count are the same" do
        der = Fixtures.read("#{unquote(name)}.tst")
        ours = Fixtures.token(unquote(name))

        assert {:ok, {:ContentInfo, _, signed_data}} = decode(der)
        [signer] = elem(signed_data, 6)

        assert ours.signer_info.signature == elem(signer, @signer_signature)

        theirs =
          case elem(signed_data, 4) do
            :asn1_NOVALUE -> []
            certificates -> certificates
          end

        assert length(ours.certificates) == length(theirs)
      end
    end
  end

  # `runtime: false` with an `:only` — the same test `scripts/core-only.sh`
  # applies to the core, so that "no hex runtime dependency" means the same
  # thing in both places.
  defp build_tool?({_name, _requirement, opts}), do: not runtime?(opts)
  defp build_tool?({_name, opts}) when is_list(opts), do: not runtime?(opts)
  defp build_tool?(_dependency), do: false

  defp runtime?(opts) do
    Keyword.get(opts, :runtime, true) != false and not Keyword.has_key?(opts, :only)
  end

  # `:code.which/1` answers `:cover_compiled` under `mix test --cover`, and
  # `:beam_lib` cannot read that — which is how the assertion below came to
  # pass for the wrong reason in one of the two modes. `:cover.is_compiled/1`
  # names the file the module was compiled from, so the check holds either way.
  defp beam(module) do
    case :code.which(module) do
      :cover_compiled ->
        # `:cover` lives in `tools`, which is not started outside a coverage
        # run, so it is asked for only when there is something to ask about —
        # and through `apply/3`, because a direct call to a module the compiler
        # cannot find is a warning, and this package's gates make a warning an
        # error.
        {:file, file} = apply(:cover, :is_compiled, [module])
        file

      path ->
        path
    end
  end

  describe "what this package is allowed to depend on" do
    test "every runtime dependency is the core, and the rest are build tools" do
      # The constraint the whole verdict was conditional on. A package that
      # needed something from hex to verify a token would be a different
      # answer to a different question, and `scripts/tsa.sh` is the gate that
      # says so on every commit; this is the same claim from inside the suite.
      for dependency <- Mix.Project.config()[:deps] do
        assert match?({:eh_surveys, [path: _]}, dependency) or
                 match?({:eh_surveys, path: _}, dependency) or
                 build_tool?(dependency),
               "unexpected dependency #{inspect(dependency)}"
      end
    end

    test "the applications it declares are OTP's own" do
      extra = Application.spec(:eh_surveys_tsa, :applications) || []

      for application <- [:crypto, :public_key, :inets, :ssl] do
        assert application in extra
      end

      # And every one of them ships with the runtime rather than being fetched.
      for application <- extra, application not in [:eh_surveys] do
        assert is_list(:code.lib_dir(application)),
               "#{application} is not part of the runtime"
      end
    end

    test "nothing this project ships calls the undocumented module" do
      # The assertion behind the moduledoc's claim, and made over the compiled
      # call graph rather than over the source text — `EhSurveys.Tsa.Der`'s
      # documentation names the module in prose, and an assertion that could
      # not tell a sentence from a call would have to choose between being
      # wrong and forbidding the explanation.
      #
      # Every module the application ships, including test support. The oracle
      # is called from a test file, which is not one of them, which is the
      # point.
      modules = Application.spec(:eh_surveys_tsa, :modules)

      inspected =
        for module <- modules,
            {:ok, {^module, [imports: imports]}} <- [:beam_lib.chunks(beam(module), [:imports])],
            do: {module, Enum.map(imports, fn {called, _function, _arity} -> called end)}

      # Asserted before the claim below, because the comprehension skips a
      # module whose chunks cannot be read — under `--cover`, or for a module
      # loaded from somewhere unexpected — and an empty list of callers would
      # then mean "nothing was looked at" while reading as "nothing calls it".
      assert length(inspected) == length(modules)

      callers = for {module, called} <- inspected, @oracle in called, do: module

      assert callers == []
    end

    test "public_key offers no documented decoder for any of these types" do
      # Why the oracle is an oracle. `der_decode/2` reaches the types
      # `public_key` documents, and CMS is not among them.
      for type <- [:SignedData, :ContentInfo, :TSTInfo] do
        assert catch_error(:public_key.der_decode(type, <<0x30, 0x00>>))
      end
    end
  end
end
