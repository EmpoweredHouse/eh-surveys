defmodule Studio.Pad do
  @moduledoc """
  The signature pad's server half: normalised coordinates in, reduced geometry
  out, once, before the digest.

  ADR 0006 retired the signature pad from the library along with the JavaScript
  canonicaliser, and named the reason: both are UI, and the frontend contract
  is data rather than components. `EhSurveys.Ink` keeps the geometry —
  `canon-v1` §6.7, a list of strokes of `[x, y]` points with both coordinates
  in `0..1`, plus the surface's width and height so the aspect ratio can be
  reproduced. Everything else is this file and `priv/static/pad.js`.

  ## Two rules the pad has to get right, and neither is negotiable

  **Coordinates are normalised, not pixels** (§6.7.2). A capture in pixels is
  bound to one device; a normalised one is redrawn faithfully at any size,
  which is what makes a signature taken on a 480-point tablet render correctly
  in a document at 800 points six years later. `EhSurveys.Ink.to_svg_path/3` is
  that operation. `[[0, 0], [10, 10]]` is rejected, and rightly.

  **Reduction happens once, before encoding** (§6.7.6). A pen sampled at sixty
  hertz produces a few thousand points for a signature that six hundred
  describe exactly as well. `EhSurveys.Ink.simplify/2` removes the rest — but
  encoding one set of points and storing another, or reducing a second time
  after the digest is taken, invalidates the record. So: on the way in, never
  on the way out, and never twice.

  ## What is not collected, which is most of what a pad could collect

  No pressure, no per-sample timing, no velocity, no tilt (§6.7.4). The dispute
  those data answer is not the dispute that occurs — what is contested is
  whether a person agreed to a document, and stroke dynamics do not answer
  that. Collecting biometric characteristics to identify somebody raises a
  data-protection question with no offsetting benefit, and a library that
  gathered them by default would make every consumer answer it.

  `priv/static/pad.js` therefore sends `[x, y]` and nothing else. It is the one
  part of this example CI does not execute, because executing it needs a
  browser — see this example's README.
  """

  alias EhSurveys.Ink

  # Chosen by looking at what it removes. At 0.002 of the surface's diagonal a
  # reduced signature is visually identical and is an order of magnitude
  # smaller; a host that cares should measure its own pad rather than inherit
  # this number. `EhSurveys.Ink.deviation/2` says what an epsilon costs.
  @method "studio_pad"

  @epsilon 0.002

  @doc """
  Builds the ink a `sign/3` takes from what the screen sent.

  The strokes arrive as lists of two-element lists of floats, already
  normalised by `pad.js`, with the surface's own width and height. Anything
  else is refused here rather than by the encoder, because the message a
  respondent's screen can act on is this one.
  """
  @spec capture(map()) :: {:ok, Ink.t()} | {:error, [EhSurveys.Ink.error()]}
  def capture(%{"strokes" => strokes, "w" => width, "h" => height}) do
    with {:ok, ink} <-
           Ink.new(%{strokes: strokes, w: width, h: height, captured_with: @method}) do
      {:ok, Ink.simplify(ink, @epsilon)}
    end
  end

  def capture(_payload) do
    {:error, [strokes: {"needs strokes, w and h, as %{module} describes", [module: Ink]}]}
  end

  @doc """
  What the reduction cost, so an example can print it rather than assert it.

  `deviation/2` is the largest distance any discarded point sat from the line
  that replaced it, in the same normalised units — so a number far below the
  width of the pen stroke is a reduction nobody can see.
  """
  @spec reduction(Ink.t(), Ink.t()) :: %{
          before: non_neg_integer(),
          after: non_neg_integer(),
          deviation: float()
        }
  def reduction(%Ink{} = captured, %Ink{} = reduced) do
    %{
      before: points(captured),
      after: points(reduced),
      deviation: Ink.deviation(captured, @epsilon)
    }
  end

  @doc """
  How this host says the signature was captured.

  It travels into the record and is read back by whoever redraws it, so it
  names *this* pad rather than the one this file was copied from. A record
  saying `"kiosk_pad"` because a module was copied is a record that is wrong
  about how it was made.
  """
  @spec method() :: String.t()
  def method, do: @method

  @doc "The epsilon this pad reduces with."
  @spec epsilon() :: float()
  def epsilon, do: @epsilon

  defp points(%Ink{strokes: strokes}), do: Enum.reduce(strokes, 0, &(length(&1) + &2))
end
