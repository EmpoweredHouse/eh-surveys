defmodule EhSurveys.Ink do
  @moduledoc """
  Signature geometry: strokes of normalised coordinates, and the surface they
  were drawn on.

  `spec/canon-v1.md` §6.7. A capture is a list of strokes, each a list of
  `[x, y]` points with both coordinates in `0..1` inclusive, plus the integer
  width and height of the surface — kept only so the original aspect ratio can
  be reproduced (§6.7.3).

  ## Why the coordinates are normalised, and what that buys

  Pixels bind geometry to one device (§6.7.2). Normalised coordinates can be
  redrawn faithfully at any size, which is what makes a signature captured on a
  480-point surface in a waiting room render correctly in a PDF at 800 points
  six years later. `to_svg_path/2` is that operation, and the suite proves it by
  redrawing one capture at three sizes and comparing shapes rather than
  numbers.

  ## No dynamic property is recorded, and this is not an omission

  No pressure, no per-sample timing, no velocity, no tilt (§6.7.4). Two
  reasons, and the second is the one that decides it:

  The dispute those data would answer is not the dispute that occurs. What is
  contested is whether a person agreed to a document, and stroke dynamics do
  not answer that — the record's own text and the host's identity process do.

  And collecting biometric characteristics to identify a person raises a
  data-protection question with no offsetting benefit here. A library that
  gathered them by default would make every consumer answer that question,
  including the ones with no use for the answer.

  **The extension path, if a future consumer genuinely needs them:** a new
  canon version. `canon-v2` may define a third element on a point, or a
  parallel member. It is not a migration and it is not a nullable column,
  because records written under `canon-v1` are two-element points forever and
  must keep verifying as two-element points (§6.7.4, §11.1).

  ## Reduction happens once, before the digest

  `simplify/2` is point reduction, and §6.7.6 is unambiguous about when it may
  run: before encoding. Encoding one set of points and storing another, or
  reducing a second time after the digest is taken, invalidates the record.
  So a host simplifies on the way in — never on the way out, and never twice.
  """

  @enforce_keys [:strokes, :w, :h]

  defstruct [:strokes, :w, :h, captured_with: nil]

  @typedoc "A point: `[x, y]`, both normalised to `0..1` inclusive (§6.7.1)."
  @type point :: [float()]

  @typedoc "One stroke: the points of a single pen-down to pen-up."
  @type stroke :: [point()]

  @type t :: %__MODULE__{
          strokes: [stroke()],
          w: pos_integer(),
          h: pos_integer(),
          captured_with: String.t() | nil
        }

  @type error :: {atom(), {String.t(), keyword()}}

  @doc """
  Builds a capture, refusing anything §6.7 refuses.

  ## Attributes

    * `:strokes` — a non-empty list of strokes, each a non-empty list of
      `[x, y]` points with both coordinates in `0..1`.
    * `:w`, `:h` — the integer dimensions of the surface drawn on.
    * `:captured_with` — an opaque host string naming the capture surface or
      tool. Recorded, never interpreted.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.5], [1.0, 0.5]]], w: 400, h: 200})
      iex> {ink.w, ink.h, length(ink.strokes)}
      {400, 200, 1}

      iex> EhSurveys.Ink.new(%{strokes: [[[0.0, 1.5]]], w: 400, h: 200})
      {:error, [strokes: {"has a coordinate outside %{range}", [range: "0..1"]}]}

  """
  @spec new(map() | keyword()) :: {:ok, t()} | {:error, [error()]}
  def new(attrs) do
    attrs = Map.new(attrs)

    with {:ok, strokes} <- take_strokes(attrs),
         {:ok, w} <- take_dimension(attrs, :w),
         {:ok, h} <- take_dimension(attrs, :h),
         {:ok, captured_with} <- take_captured_with(attrs) do
      {:ok, %__MODULE__{strokes: strokes, w: w, h: h, captured_with: captured_with}}
    end
  end

  @doc """
  Reduces the number of points with the Ramer–Douglas–Peucker algorithm,
  keeping every original point within `epsilon` of the simplified outline.

  Deterministic and idempotent: the same input always yields the same output,
  and simplifying an already-simplified capture changes nothing. Both are
  property-tested rather than asserted, because a reduction that is not
  idempotent cannot be reasoned about once §6.7.6 forbids a second pass.

  `epsilon` is in normalised units, so it means the same thing on every
  surface: `0.01` is one per cent of the width, whatever the device was.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{
      ...>   strokes: [[[0.0, 0.0], [0.5, 0.001], [1.0, 0.0]]], w: 400, h: 200})
      iex> simplified = EhSurveys.Ink.simplify(ink, 0.01)
      iex> simplified.strokes
      [[[0.0, 0.0], [1.0, 0.0]]]

  """
  @spec simplify(t(), float()) :: t()
  def simplify(%__MODULE__{} = ink, epsilon) when is_number(epsilon) and epsilon >= 0 do
    %{ink | strokes: Enum.map(ink.strokes, &reduce(&1, epsilon))}
  end

  @doc """
  The greatest distance from any original point to the outline it would be
  reduced to, in normalised units.

  This is what makes an epsilon choosable rather than guessed: it answers "how
  far from the truth would this reduction be" before the reduction is kept.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{
      ...>   strokes: [[[0.0, 0.0], [0.5, 0.02], [1.0, 0.0]]], w: 400, h: 200})
      iex> EhSurveys.Ink.deviation(ink, 0.05) |> Float.round(2)
      0.02
      iex> EhSurveys.Ink.deviation(ink, 0.001)
      0.0

  """
  @spec deviation(t(), float()) :: float()
  def deviation(%__MODULE__{} = ink, epsilon) when is_number(epsilon) and epsilon >= 0 do
    ink.strokes
    |> Enum.map(fn stroke -> stroke_deviation(stroke, reduce(stroke, epsilon)) end)
    |> Enum.max(fn -> 0.0 end)
  end

  @doc """
  The §6.7 shape, keyed as the payload keys it: `h`, `strokes`, `w`.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.5]]], w: 400, h: 200})
      iex> EhSurveys.Ink.to_payload(ink)
      %{"h" => 200, "strokes" => [[[0.0, 0.5]]], "w" => 400}

  """
  @spec to_payload(t()) :: map()
  def to_payload(%__MODULE__{} = ink) do
    %{"h" => ink.h, "strokes" => ink.strokes, "w" => ink.w}
  end

  @doc """
  Reads a capture back from the §6.7 shape, as it comes out of a record.

  `captured_with` is not in the payload — it is a column beside it, because it
  describes the equipment rather than the geometry — so it is supplied here.

  ## Examples

      iex> EhSurveys.Ink.from_payload(%{"h" => 200, "strokes" => [[[0.0, 0.5]]], "w" => 400})
      {:ok, %EhSurveys.Ink{strokes: [[[0.0, 0.5]]], w: 400, h: 200, captured_with: nil}}

  """
  @spec from_payload(map(), String.t() | nil) :: {:ok, t()} | {:error, [error()]}
  def from_payload(payload, captured_with \\ nil)

  def from_payload(%{"h" => h, "strokes" => strokes, "w" => w}, captured_with) do
    new(%{strokes: strokes, w: w, h: h, captured_with: captured_with})
  end

  def from_payload(_payload, _captured_with) do
    {:error, [strokes: {"is not the %{shape} of canon-v1 §6.7", [shape: "h, strokes, w"]}]}
  end

  @doc """
  An SVG path, redrawn at any size.

  The width and height are the target, and the aspect ratio of the *capture*
  is preserved inside them — an 800×200 target for a 400×200 capture draws at
  400×200 scale and is centred, rather than stretching a signature sideways.
  That is what normalised coordinates are for (§6.7.2).

  Coordinates are rendered at four decimal places, which is the scale the
  record is carried at (§3.3.1), so the path cannot claim precision the record
  does not have.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 1.0]]], w: 100, h: 100})
      iex> EhSurveys.Ink.to_svg_path(ink, 200, 200)
      "M 0 0 L 200 200"

  """
  @spec to_svg_path(t(), pos_integer(), pos_integer()) :: String.t()
  def to_svg_path(%__MODULE__{} = ink, width, height)
      when is_integer(width) and width > 0 and is_integer(height) and height > 0 do
    {scale, offset_x, offset_y} = fit(ink, width, height)

    ink.strokes
    |> Enum.map(fn stroke -> stroke_path(stroke, ink, scale, offset_x, offset_y) end)
    |> Enum.join(" ")
  end

  @doc """
  Whether a capture looks like somebody signed rather than tapped.

  **This is not identification, and it is not evidence about who signed.** It
  cannot be: no dynamic property is recorded, and geometry does not identify a
  person. What it catches is an empty or accidental capture — a single tap, a
  stray dot, a line drawn by a sleeve — which is a real failure at a desk and
  is worth catching before the record is sealed rather than after.

  Three measures, and a host may reasonably disagree with the thresholds and
  pass its own:

    * `:min_points` — how many points in total (default 8)
    * `:min_length` — the total path length in normalised units (default 0.2)
    * `:min_extent` — the larger side of the bounding box (default 0.1)

  ## Examples

      iex> {:ok, dot} = EhSurveys.Ink.new(%{strokes: [[[0.5, 0.5]]], w: 400, h: 200})
      iex> EhSurveys.Ink.plausible?(dot)
      false

  """
  @spec plausible?(t(), keyword()) :: boolean()
  def plausible?(%__MODULE__{} = ink, opts \\ []) do
    measures = measure(ink)

    measures.points >= Keyword.get(opts, :min_points, 8) and
      measures.length >= Keyword.get(opts, :min_length, 0.2) and
      measures.extent >= Keyword.get(opts, :min_extent, 0.1)
  end

  @doc """
  The measures `plausible?/2` decides on, so a host can decide differently.

  ## Examples

      iex> {:ok, ink} = EhSurveys.Ink.new(%{strokes: [[[0.0, 0.0], [1.0, 0.0]]], w: 400, h: 200})
      iex> EhSurveys.Ink.measure(ink)
      %{strokes: 1, points: 2, length: 1.0, extent: 1.0}

  """
  @spec measure(t()) :: %{
          strokes: non_neg_integer(),
          points: non_neg_integer(),
          length: float(),
          extent: float()
        }
  def measure(%__MODULE__{} = ink) do
    points = Enum.concat(ink.strokes)

    %{
      strokes: length(ink.strokes),
      points: length(points),
      length: Enum.sum(Enum.map(ink.strokes, &path_length/1)),
      extent: extent(points)
    }
  end

  # --- construction ----------------------------------------------------------

  defp take_strokes(attrs) do
    case Map.get(attrs, :strokes) do
      strokes when is_list(strokes) and strokes != [] -> validate_strokes(strokes)
      _other -> {:error, [strokes: {"must be a non-empty list of strokes", []}]}
    end
  end

  defp validate_strokes(strokes) do
    cond do
      not Enum.all?(strokes, &(is_list(&1) and &1 != [])) ->
        {:error, [strokes: {"must each be a non-empty list of points", []}]}

      not Enum.all?(Enum.concat(strokes), &point?/1) ->
        {:error, [strokes: {"must each be %{shape}", [shape: "[x, y]"]}]}

      not Enum.all?(Enum.concat(strokes), &in_range?/1) ->
        {:error, [strokes: {"has a coordinate outside %{range}", [range: "0..1"]}]}

      true ->
        {:ok, strokes}
    end
  end

  defp point?([x, y]) when is_number(x) and is_number(y), do: true
  defp point?(_point), do: false

  defp in_range?([x, y]), do: x >= 0 and x <= 1 and y >= 0 and y <= 1

  defp take_dimension(attrs, key) do
    case Map.get(attrs, key) do
      value when is_integer(value) and value > 0 ->
        {:ok, value}

      _other ->
        {:error,
         [
           {key,
            {"must be the surface's %{key} as a positive integer, so the aspect ratio " <>
               "can be reproduced", [key: key]}}
         ]}
    end
  end

  defp take_captured_with(attrs) do
    case Map.get(attrs, :captured_with) do
      nil -> {:ok, nil}
      value when is_binary(value) and value != "" -> {:ok, value}
      _other -> {:error, [captured_with: {"must be an opaque reference, or absent", []}]}
    end
  end

  # --- Ramer–Douglas–Peucker -------------------------------------------------

  defp reduce(stroke, _epsilon) when length(stroke) < 3, do: stroke

  defp reduce(stroke, epsilon) do
    first = hd(stroke)
    last = List.last(stroke)
    {index, distance} = farthest(stroke, first, last)

    if distance > epsilon do
      left = Enum.take(stroke, index + 1)
      right = Enum.drop(stroke, index)

      reduce(left, epsilon) ++ tl(reduce(right, epsilon))
    else
      [first, last]
    end
  end

  defp farthest(stroke, first, last) do
    stroke
    |> Enum.with_index()
    |> Enum.slice(1..-2//1)
    |> Enum.map(fn {point, index} -> {index, distance_to_segment(point, first, last)} end)
    |> Enum.max_by(&elem(&1, 1), fn -> {0, 0.0} end)
  end

  # Perpendicular distance from a point to the segment first–last, with the
  # degenerate case — a segment of zero length — falling back to the distance
  # to the point itself. Without that clause a closed stroke divides by zero.
  defp distance_to_segment([px, py], [ax, ay], [bx, by]) do
    dx = bx - ax
    dy = by - ay
    square = dx * dx + dy * dy

    if square == 0 do
      hypot(px - ax, py - ay)
    else
      t = ((px - ax) * dx + (py - ay) * dy) / square
      t = min(max(t, 0.0), 1.0)
      hypot(px - (ax + t * dx), py - (ay + t * dy))
    end
  end

  defp stroke_deviation(stroke, simplified) do
    stroke
    |> Enum.map(fn point -> distance_to_polyline(point, simplified) end)
    |> Enum.max(fn -> 0.0 end)
  end

  defp distance_to_polyline(point, [single]), do: distance_to_segment(point, single, single)

  defp distance_to_polyline(point, polyline) do
    polyline
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [a, b] -> distance_to_segment(point, a, b) end)
    |> Enum.min(fn -> 0.0 end)
  end

  defp path_length(stroke) do
    stroke
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.map(fn [[ax, ay], [bx, by]] -> hypot(bx - ax, by - ay) end)
    |> Enum.sum()
  end

  # No clause for an empty list: `new/1` refuses an empty capture and an empty
  # stroke, so a capture that exists has at least one point.
  defp extent(points) do
    xs = Enum.map(points, &hd/1)
    ys = Enum.map(points, &List.last/1)

    max(Enum.max(xs) - Enum.min(xs), Enum.max(ys) - Enum.min(ys)) * 1.0
  end

  defp hypot(dx, dy), do: :math.sqrt(dx * dx + dy * dy)

  # --- rendering -------------------------------------------------------------

  # The capture's aspect ratio wins: a signature is not stretched to fill a box
  # of a different shape, it is scaled to fit and centred. A stretched
  # signature is a different signature to anybody comparing them.
  defp fit(ink, width, height) do
    scale = min(width / ink.w, height / ink.h)
    drawn_width = ink.w * scale
    drawn_height = ink.h * scale

    {scale * 1.0, (width - drawn_width) / 2, (height - drawn_height) / 2}
  end

  defp stroke_path(stroke, ink, scale, offset_x, offset_y) do
    [first | rest] = Enum.map(stroke, &place(&1, ink, scale, offset_x, offset_y))

    ["M", first | Enum.flat_map(rest, fn point -> ["L", point] end)]
    |> Enum.join(" ")
  end

  # A normalised coordinate is a fraction of the *surface*, so it is multiplied
  # by the surface's own dimensions and then by the fit scale. Doing it in the
  # other order, or forgetting the surface, is how a signature ends up stretched.
  defp place([x, y], ink, scale, offset_x, offset_y) do
    "#{trim(offset_x + x * ink.w * scale)} #{trim(offset_y + y * ink.h * scale)}"
  end

  defp trim(value) do
    rounded = Float.round(value * 1.0, 4)

    if rounded == Float.round(rounded, 0) do
      rounded |> trunc() |> Integer.to_string()
    else
      Float.to_string(rounded)
    end
  end
end
