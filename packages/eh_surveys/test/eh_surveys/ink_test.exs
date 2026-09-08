defmodule EhSurveys.InkTest do
  use ExUnit.Case, async: true
  use ExUnitProperties

  alias EhSurveys.Ink

  doctest Ink

  describe "new/1" do
    test "takes strokes of normalised points and the surface they were drawn on" do
      {:ok, ink} =
        Ink.new(%{
          strokes: [[[0.0, 0.5], [1.0, 0.5]], [[0.25, 0.0], [0.25, 1.0]]],
          w: 480,
          h: 240,
          captured_with: "pen-2"
        })

      assert length(ink.strokes) == 2
      assert ink.w == 480
      assert ink.h == 240
      assert ink.captured_with == "pen-2"
    end

    test "refuses a coordinate outside 0..1, per §6.7.1" do
      for point <- [[0.0, 1.5], [-0.1, 0.5], [1.0001, 0.0], [0.5, -0.0001]] do
        assert Ink.new(%{strokes: [[point]], w: 400, h: 200}) ==
                 {:error, [strokes: {"has a coordinate outside %{range}", [range: "0..1"]}]}
      end

      # The bounds are inclusive.
      assert {:ok, _ink} = Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 1.0]]], w: 400, h: 200})
    end

    test "refuses a point that is not [x, y]" do
      for stroke <- [[[0.5]], [[0.5, 0.5, 0.5]], [["0.5", "0.5"]], [%{x: 0.5, y: 0.5}]] do
        assert {:error, [strokes: {message, _opts}]} =
                 Ink.new(%{strokes: [stroke], w: 400, h: 200})

        assert message =~ "must each be"
      end
    end

    test "refuses an empty capture and an empty stroke" do
      assert {:error, [strokes: {"must be a non-empty list of strokes", []}]} =
               Ink.new(%{strokes: [], w: 400, h: 200})

      assert {:error, [strokes: {"must each be a non-empty list of points", []}]} =
               Ink.new(%{strokes: [[]], w: 400, h: 200})

      assert {:error, [strokes: _error]} = Ink.new(%{w: 400, h: 200})
    end

    test "requires the surface dimensions, because §6.7.3 keeps the aspect ratio" do
      for {key, attrs} <- [
            {:w, %{strokes: [[[0.0, 0.0]]], h: 200}},
            {:h, %{strokes: [[[0.0, 0.0]]], w: 400}},
            {:w, %{strokes: [[[0.0, 0.0]]], w: 0, h: 200}},
            {:h, %{strokes: [[[0.0, 0.0]]], w: 400, h: 200.0}}
          ] do
        assert {:error, [{^key, {message, _opts}}]} = Ink.new(attrs)
        assert message =~ "positive integer"
      end
    end

    test "refuses a captured_with that is not an opaque reference" do
      assert {:error, [captured_with: _error]} =
               Ink.new(%{strokes: [[[0.0, 0.0]]], w: 4, h: 2, captured_with: ""})
    end
  end

  describe "no dynamic property is recorded" do
    test "a point is two numbers, and there is nowhere to put a third" do
      # §6.7.4: no pressure, no timing, no velocity, no tilt. A capture that
      # carries them is not a canon-v1 capture, and this is where that is
      # enforced rather than merely stated.
      assert {:error, [strokes: _error]} =
               Ink.new(%{strokes: [[[0.5, 0.5, 0.9]]], w: 400, h: 200})

      assert Enum.sort(Map.keys(Map.from_struct(%Ink{strokes: [], w: 1, h: 1}))) ==
               [:captured_with, :h, :strokes, :w]
    end

    test "the moduledoc says why, and how the extension would work" do
      {:docs_v1, _line, _lang, _format, %{"en" => moduledoc}, _meta, _docs} =
        Code.fetch_docs(Ink)

      assert moduledoc =~ "pressure"
      assert moduledoc =~ "biometric"
      assert moduledoc =~ "canon-v2"
      assert moduledoc =~ "not a migration"
    end
  end

  describe "simplify/2" do
    test "drops a point that is within epsilon of the line through its neighbours" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [0.5, 0.001], [1.0, 0.0]]], w: 400, h: 200})

      assert Ink.simplify(ink, 0.01).strokes == [[[0.0, 0.0], [1.0, 0.0]]]
    end

    test "keeps a point that is not" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [0.5, 0.4], [1.0, 0.0]]], w: 400, h: 200})

      assert Ink.simplify(ink, 0.01).strokes == ink.strokes
    end

    test "keeps the first and last point of every stroke" do
      {:ok, ink} =
        Ink.new(%{
          strokes: [
            [[0.0, 0.0], [0.2, 0.0], [0.4, 0.0], [1.0, 0.0]],
            [[0.1, 1.0], [0.9, 1.0]]
          ],
          w: 400,
          h: 200
        })

      simplified = Ink.simplify(ink, 0.05)

      for {original, reduced} <- Enum.zip(ink.strokes, simplified.strokes) do
        assert hd(reduced) == hd(original)
        assert List.last(reduced) == List.last(original)
      end
    end

    test "an epsilon of zero keeps everything that is not exactly collinear" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [0.5, 0.5], [1.0, 1.0]]], w: 400, h: 200})

      assert Ink.simplify(ink, 0.0).strokes == [[[0.0, 0.0], [1.0, 1.0]]]
    end

    test "leaves the surface and the capture reference alone" do
      {:ok, ink} =
        Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 0.0]]], w: 400, h: 200, captured_with: "pen-2"})

      simplified = Ink.simplify(ink, 0.1)

      assert simplified.w == 400
      assert simplified.h == 200
      assert simplified.captured_with == "pen-2"
    end
  end

  describe "simplify/2 as a property" do
    property "is idempotent: reducing a reduced capture changes nothing" do
      # §6.7.6 forbids a second reduction after the digest is taken, which
      # means a reduction that is not idempotent cannot be reasoned about at
      # all: whether the record matched its bytes would depend on how many
      # times somebody had run it.
      check all(ink <- ink(), epsilon <- epsilon()) do
        once = Ink.simplify(ink, epsilon)
        twice = Ink.simplify(once, epsilon)

        assert twice.strokes == once.strokes
      end
    end

    property "is deterministic: the same input gives the same output" do
      check all(ink <- ink(), epsilon <- epsilon()) do
        assert Ink.simplify(ink, epsilon).strokes == Ink.simplify(ink, epsilon).strokes
      end
    end

    property "stays within its epsilon: no original point deviates further" do
      # This is what makes an epsilon a promise rather than a knob.
      check all(ink <- ink(), epsilon <- epsilon()) do
        assert Ink.deviation(ink, epsilon) <= epsilon + 1.0e-9,
               "deviation #{Ink.deviation(ink, epsilon)} exceeded epsilon #{epsilon}"
      end
    end

    property "never adds a point, and never leaves a stroke shorter than two" do
      check all(ink <- ink(), epsilon <- epsilon()) do
        simplified = Ink.simplify(ink, epsilon)

        for {original, reduced} <- Enum.zip(ink.strokes, simplified.strokes) do
          assert length(reduced) <= length(original)
          assert length(reduced) >= min(length(original), 2)
        end
      end
    end
  end

  describe "to_svg_path/3 — the round trip at another size" do
    setup do
      # A capture on a 480×240 surface: two strokes, an M and a flourish.
      {:ok, ink} =
        Ink.new(%{
          strokes: [
            [[0.1, 0.8], [0.2, 0.2], [0.3, 0.7], [0.4, 0.2], [0.5, 0.8]],
            [[0.55, 0.5], [0.75, 0.45], [0.9, 0.6]]
          ],
          w: 480,
          h: 240
        })

      %{ink: ink}
    end

    test "redraws at a different size without deforming the signature", %{ink: ink} do
      # This is the test that justifies normalised coordinates. Store, read
      # back, redraw at three sizes, and compare *shape*: the ratio between any
      # two distances in the drawing must be the same at every size, which is
      # what "no visible deformation" means precisely.
      {:ok, read_back} = ink |> Ink.to_payload() |> Ink.from_payload()

      assert read_back.strokes == ink.strokes

      shapes =
        for {width, height} <- [{480, 240}, {960, 480}, {120, 60}] do
          read_back |> Ink.to_svg_path(width, height) |> points() |> normalise()
        end

      assert length(Enum.uniq(shapes)) == 1,
             "the same capture drew a different shape at a different size"
    end

    test "preserves the capture's aspect ratio inside a box of another shape", %{ink: ink} do
      # An 800×200 target for a 480×240 capture must not stretch the signature
      # sideways: it draws at the largest size that fits and centres it.
      path = Ink.to_svg_path(ink, 800, 200)
      {xs, ys} = path |> points() |> Enum.unzip()

      drawn_width = Enum.max(xs) - Enum.min(xs)
      drawn_height = Enum.max(ys) - Enum.min(ys)

      captured_width = (0.9 - 0.1) * 480
      captured_height = (0.8 - 0.2) * 240

      assert_in_delta drawn_width / drawn_height, captured_width / captured_height, 0.001

      # And it is centred: the drawing is 400 wide inside 800.
      assert Enum.min(xs) > 100
    end

    test "starts each stroke with a move and continues with lines", %{ink: ink} do
      path = Ink.to_svg_path(ink, 480, 240)

      assert String.starts_with?(path, "M ")
      assert length(String.split(path, "M ")) == 3, "one move per stroke"
      assert path =~ "L "
    end

    test "renders at the scale the record is carried at", %{ink: ink} do
      # §3.3.1: four fractional digits. A path claiming more precision than the
      # record has would be inventing it.
      for coordinate <-
            ink |> Ink.to_svg_path(377, 191) |> String.split([" ", "M", "L"], trim: true) do
        case String.split(coordinate, ".") do
          [_whole] -> :ok
          [_whole, fraction] -> assert String.length(fraction) <= 4
        end
      end
    end

    test "refuses a target that is not a positive size", %{ink: ink} do
      assert_raise FunctionClauseError, fn -> Ink.to_svg_path(ink, 0, 100) end
      assert_raise FunctionClauseError, fn -> Ink.to_svg_path(ink, 100, -1) end
    end
  end

  describe "from_payload/2" do
    test "round trips through the §6.7 shape" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.5], [1.0, 0.5]]], w: 400, h: 200})

      assert Ink.to_payload(ink) == %{
               "h" => 200,
               "strokes" => [[[0.0, 0.5], [1.0, 0.5]]],
               "w" => 400
             }

      assert {:ok, read_back} = Ink.from_payload(Ink.to_payload(ink), "pen-2")
      assert read_back.strokes == ink.strokes
      assert read_back.captured_with == "pen-2"
    end

    test "refuses anything that is not that shape" do
      for payload <- [%{}, %{"strokes" => []}, %{"h" => 1, "w" => 1}, "strokes"] do
        assert {:error, [strokes: _error]} = Ink.from_payload(payload)
      end
    end

    test "refuses a payload whose coordinates are out of range" do
      assert {:error, [strokes: _error]} =
               Ink.from_payload(%{"h" => 1, "w" => 1, "strokes" => [[[2.0, 0.0]]]})
    end
  end

  describe "plausible?/2" do
    test "rejects a tap, a dot and a stray line" do
      for strokes <- [[[[0.5, 0.5]]], [[[0.5, 0.5], [0.51, 0.5]]]] do
        {:ok, ink} = Ink.new(%{strokes: strokes, w: 400, h: 200})
        refute Ink.plausible?(ink)
      end
    end

    test "accepts something signature-shaped" do
      {:ok, ink} =
        Ink.new(%{
          strokes: [
            [[0.1, 0.8], [0.2, 0.2], [0.3, 0.7], [0.4, 0.2], [0.5, 0.8]],
            [[0.55, 0.5], [0.65, 0.4], [0.75, 0.45], [0.9, 0.6]]
          ],
          w: 480,
          h: 240
        })

      assert Ink.plausible?(ink)
    end

    test "the thresholds are the host's to disagree with" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 1.0]]], w: 400, h: 200})

      refute Ink.plausible?(ink)
      assert Ink.plausible?(ink, min_points: 2, min_length: 1.0, min_extent: 0.5)
    end

    test "measure/1 exposes what the decision was made on" do
      {:ok, ink} = Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 0.0]], [[0.0, 1.0]]], w: 4, h: 2})

      assert Ink.measure(ink) == %{strokes: 2, points: 3, length: 1.0, extent: 1.0}
    end

    test "says nothing about who signed, and the docs say so" do
      {:docs_v1, _line, _lang, _format, _moduledoc, _meta, docs} = Code.fetch_docs(Ink)

      {_kind, _anno, _sig, %{"en" => doc}, _meta} =
        Enum.find(docs, &match?({{:function, :plausible?, 2}, _, _, _, _}, &1))

      assert doc =~ "not identification"
      assert doc =~ "geometry does not identify a"
    end
  end

  # --- generators ------------------------------------------------------------

  defp coordinate do
    # Rounded, because a capture arrives from a surface with finite resolution
    # and the record is carried at scale 4 anyway.
    map(integer(0..10_000), &(&1 / 10_000))
  end

  defp point do
    fixed_list([coordinate(), coordinate()])
  end

  defp stroke do
    list_of(point(), min_length: 1, max_length: 40)
  end

  defp ink do
    gen all(
          strokes <- list_of(stroke(), min_length: 1, max_length: 4),
          w <- integer(1..2000),
          h <- integer(1..2000)
        ) do
      {:ok, ink} = Ink.new(%{strokes: strokes, w: w, h: h})
      ink
    end
  end

  defp epsilon do
    map(integer(0..2000), &(&1 / 10_000))
  end

  # --- helpers ---------------------------------------------------------------

  defp points(path) do
    path
    |> String.split([" ", "M", "L"], trim: true)
    |> Enum.map(&String.to_float(with_point(&1)))
    |> Enum.chunk_every(2)
    |> Enum.map(fn [x, y] -> {x, y} end)
  end

  defp with_point(number) do
    if String.contains?(number, "."), do: number, else: number <> ".0"
  end

  # A shape, independent of size: every coordinate as a fraction of the
  # drawing's own bounding box. Two drawings of the same signature at different
  # sizes have the same shape; a stretched one does not.
  defp normalise(points) do
    {xs, ys} = Enum.unzip(points)
    {min_x, max_x} = Enum.min_max(xs)
    {min_y, max_y} = Enum.min_max(ys)

    width = max(max_x - min_x, 1.0e-9)
    height = max(max_y - min_y, 1.0e-9)

    Enum.map(points, fn {x, y} ->
      {Float.round((x - min_x) / width, 3), Float.round((y - min_y) / height, 3)}
    end)
  end
end
