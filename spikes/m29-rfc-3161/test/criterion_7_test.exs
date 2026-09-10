defmodule Spike.Criterion7Test do
  @moduledoc """
  Criterion 7 — the cost is bounded, and nothing undocumented is load-bearing.

  The cost itself is reported by `mix spike.report` and argued in the ADR. What
  is asserted here is the part a test can hold: that the hand-written reader
  agrees with OTP's own CMS decoder about the bytes that matter, and that the
  decoder it agrees with is used **only** here.
  """
  use ExUnit.Case, async: true

  alias Spike.Fixtures

  # OTP's CMS module, which `public_key` ships compiled and does not document.
  # Named once, in a test, on purpose: an oracle is the honest use of an
  # undocumented module, because a test that stops compiling when OTP renames
  # it costs an afternoon and a verification path that stops working costs a
  # record.
  @oracle :"CryptographicMessageSyntax-2009"

  # `SignerInfo ::= SEQUENCE { version, sid, digestAlgorithm, signedAttrs,
  # signatureAlgorithm, signature, unsignedAttrs }`, as the generated record
  # orders them.
  @signer_signature 6

  describe "criterion 7 — the reader agrees with OTP's own decoder" do
    for name <- ~w(live stale bare stamp1 stamp2) do
      test "#{name}: the encapsulated TSTInfo bytes are the same bytes" do
        der = Fixtures.read("#{unquote(name)}.tst")
        ours = Fixtures.token(unquote(name))

        assert {:ok, {:ContentInfo, content_type, signed_data}} =
                 @oracle.decode(:ContentInfo, der)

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

        assert {:ok, {:ContentInfo, _, signed_data}} = @oracle.decode(:ContentInfo, der)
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

  # `:code.which/1` answers `:cover_compiled` under `mix test --cover`, and
  # `:beam_lib` cannot read that — which is how the assertion below came to
  # pass for the wrong reason in one of the two modes. `:cover.is_compiled/1`
  # names the file the module was compiled from, so the check holds either way.
  defp beam(module) do
    case :code.which(module) do
      :cover_compiled ->
        # `:cover` lives in `tools`, which is not started outside a coverage
        # run, so it is asked for only when there is something to ask about.
        {:file, file} = :cover.is_compiled(module)
        file

      path ->
        path
    end
  end

  describe "criterion 7 — what the spike is allowed to depend on" do
    test "there is no hex dependency, only a path to the core" do
      # The constraint the whole verdict is conditional on. A `go` that needed
      # a package from hex would be a verdict about something else, and
      # `CLAUDE.md`'s core-only gate is the reason.
      for dependency <- Mix.Project.config()[:deps] do
        assert match?({:eh_surveys, [path: _]}, dependency) or
                 match?({:eh_surveys, path: _}, dependency),
               "unexpected dependency #{inspect(dependency)}"
      end
    end

    test "the applications it starts are OTP's own" do
      assert Mix.Project.config()[:app] == :m29_spike

      extra = Application.spec(:m29_spike, :applications) || []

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
      # call graph rather than over the source text — `Spike.Der`'s
      # documentation names the module in prose, and an assertion that could
      # not tell a sentence from a call would have to choose between being
      # wrong and forbidding the explanation.
      #
      # Every module the application ships, including test support. The oracle
      # is called from a test file, which is not one of them, which is the
      # point.
      modules = Application.spec(:m29_spike, :modules)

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
