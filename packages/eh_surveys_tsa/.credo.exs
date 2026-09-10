%{
  configs: [
    %{
      name: "default",
      files: %{included: ["lib/", "test/", "mix.exs"]},
      strict: true,
      checks: %{
        enabled: [
          {Credo.Check.Readability.StrictModuleLayout, []},
          {Credo.Check.Readability.MaxLineLength, max_length: 100},
          {Credo.Check.Design.TagTODO, exit_status: 2},
          {Credo.Check.Design.TagFIXME, exit_status: 2}
        ]
      }
    }
  ]
}
