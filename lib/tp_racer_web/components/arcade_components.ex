defmodule TpRacerWeb.ArcadeComponents do
  @moduledoc """
  Building blocks for the pastel arcade look: the logo, dark panels, chips,
  the pixel sprites (toilet roll, poop) and the hanging roll graphic.

  Colours and fonts come from the `@theme` in `assets/css/app.css`
  (`bg-ink`, `text-mint`, `font-pixel`, ...).

  Sprites are pixel art, so they are only ever drawn at whole-number scales
  with the `px` class (`image-rendering: pixelated`).
  """
  use Phoenix.Component

  use Phoenix.VerifiedRoutes,
    endpoint: TpRacerWeb.Endpoint,
    router: TpRacerWeb.Router,
    statics: TpRacerWeb.static_paths()

  # Native sprite sizes in pixels
  @roll {32, 31}
  @roll_race {29, 32}
  @roll_hang {32, 25}
  @poop {18, 18}

  # Torn paper edge, 2 x 18 sprite pixels: ink outline + the paper teeth.
  @edge_ink "M0 0h2v1H0zM0 17h2v1H0zM0 1h1v1H0zM0 3h1v2H0zM0 6h1v2H0zM0 9h1v2H0zM0 13h1v1H0zM0 16h1v1H0zM1 2h1v1H1zM1 5h1v1H1zM1 8h1v1H1zM1 11h1v2H1zM1 14h1v2H1z"
  @edge_paper "M1 1h1v1H1zM1 3h1v2H1zM1 6h1v2H1zM1 9h1v2H1zM1 13h1v1H1zM1 16h1v1H1z"

  @doc "Size in pixels of a sprite at a whole-number `scale`."
  def sprite_size(:roll, scale), do: scale_size(@roll, scale)
  def sprite_size(:roll_race, scale), do: scale_size(@roll_race, scale)
  def sprite_size(:roll_hang, scale), do: scale_size(@roll_hang, scale)
  def sprite_size(:poop, scale), do: scale_size(@poop, scale)

  defp scale_size({w, h}, scale), do: {w * scale, h * scale}

  @doc """
  The TP RACER wordmark, linking home. `size="lg"` adds the row of stars
  under it, as on the race and room screens.
  """
  attr :size, :string, default: "sm", values: ~w(sm md lg)
  attr :class, :any, default: nil

  def logo(assigns) do
    ~H"""
    <div class={["flex flex-col gap-2", @class]}>
      <.link
        navigate={~p"/"}
        class={[
          "grad font-pixel no-underline",
          @size == "sm" && "text-sm",
          @size == "md" && "text-[22px] tracking-[2px]",
          @size == "lg" && "text-[30px] tracking-[3px]"
        ]}
      >
        TP RACER
      </.link>
      <.stars :if={@size == "lg"} />
    </div>
    """
  end

  @doc "A row of five pixel stars."
  attr :size, :integer, default: 14
  attr :class, :any, default: nil

  def stars(assigns) do
    ~H"""
    <div aria-hidden="true" class={["flex gap-2.5 pl-1", @class]}>
      <svg
        :for={_ <- 1..5}
        width={@size}
        height={@size}
        viewBox="0 0 7 7"
        class="px"
      >
        <path fill="#FFE29A" d="M3 0h1v2h3v1H5v1h1v3H5V6H2v1H1V4h1V3H0V2h3z" />
      </svg>
    </div>
    """
  end

  @doc """
  A pixel arrow in the text colour. `scale` is CSS px per sprite pixel.
  """
  attr :dir, :string, default: "right", values: ~w(right left)
  attr :scale, :integer, default: 2
  attr :class, :any, default: nil

  def arrow(assigns) do
    ~H"""
    <svg
      class={["px inline-block shrink-0", @dir == "left" && "-scale-x-100", @class]}
      width={3 * @scale}
      height={5 * @scale}
      viewBox="0 0 3 5"
      aria-hidden="true"
    >
      <path fill="currentColor" d="M0 0h1v5H0zM1 1h1v3H1zM2 2h1v1H2z" />
    </svg>
    """
  end

  @doc "A dark CRT-style panel with scanlines and a rounded purple border."
  attr :class, :any, default: nil
  attr :tag, :string, default: "section"
  attr :rest, :global
  slot :inner_block, required: true

  def panel(assigns) do
    ~H"""
    <.dynamic_tag
      tag_name={@tag}
      class={[
        "scan rounded-3xl border-[6px] border-edge bg-ink shadow-[inset_0_0_60px_rgba(143,233,225,.10)]",
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </.dynamic_tag>
    """
  end

  @doc "A small chamfered label, like HOST / YOU / GUEST."
  attr :color, :string, default: "panel", values: ~w(panel mint lilac blush butter)
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def chip(assigns) do
    ~H"""
    <span
      class={[
        "cham-s inline-block px-2 py-1 font-silk text-[11px] leading-none",
        chip_color(@color),
        @class
      ]}
      {@rest}
    >
      {render_slot(@inner_block)}
    </span>
    """
  end

  defp chip_color("panel"), do: "bg-panel text-cream"
  defp chip_color("mint"), do: "bg-mint text-ink"
  defp chip_color("lilac"), do: "bg-lilac text-ink"
  defp chip_color("blush"), do: "bg-blush text-ink"
  defp chip_color("butter"), do: "bg-butter text-ink"

  @doc "A small grey label in the Silkscreen font."
  attr :class, :any, default: nil
  attr :rest, :global
  slot :inner_block, required: true

  def label_text(assigns) do
    ~H"""
    <div class={["font-silk text-sm uppercase text-mute", @class]} {@rest}>
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc "A dashed divider with a label in the middle, e.g. OR CONTINUE WITH."
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def or_divider(assigns) do
    ~H"""
    <div class={["flex items-center gap-3 font-silk text-[13px] text-mute", @class]}>
      <div class="flex-1 border-t-[3px] border-dashed border-rule"></div>
      {render_slot(@inner_block)}
      <div class="flex-1 border-t-[3px] border-dashed border-rule"></div>
    </div>
    """
  end

  @doc "A stat tile: small label over a big pixel number."
  attr :label, :string, required: true
  attr :value, :any, required: true
  attr :color, :string, default: "mint", values: ~w(mint lilac butter blush cream)
  attr :size, :string, default: "lg", values: ~w(sm lg)
  attr :class, :any, default: nil
  attr :rest, :global

  def stat_tile(assigns) do
    ~H"""
    <div
      class={[
        "flex flex-col gap-2.5 bg-panel",
        if(@size == "lg", do: "cham px-[22px] py-[18px]", else: "cham-s items-center p-2.5"),
        @class
      ]}
      {@rest}
    >
      <.label_text class={@size == "sm" && "text-xs"}>{@label}</.label_text>
      <div class={[
        text_color(@color),
        if(@size == "lg", do: "font-pixel text-2xl", else: "text-[34px] leading-none")
      ]}>
        {@value}
      </div>
    </div>
    """
  end

  defp text_color("mint"), do: "text-mint"
  defp text_color("lilac"), do: "text-lilac"
  defp text_color("butter"), do: "text-butter"
  defp text_color("blush"), do: "text-blush"
  defp text_color("cream"), do: "text-cream"

  @doc """
  A finishing place badge: 1ST (butter), 2ND (lilac), 3RD (pink), the rest
  plain. `nil` means the player didn't finish.
  """
  attr :rank, :integer, default: nil
  attr :size, :string, default: "md", values: ~w(md lg)
  attr :class, :any, default: nil

  def place_badge(assigns) do
    ~H"""
    <span class={[
      "inline-block min-w-11 text-center font-pixel",
      if(@size == "lg", do: "cham px-5 py-3.5 text-base", else: "cham-s px-2 py-2.5 text-sm"),
      place_color(@rank),
      @class
    ]}>
      {ordinal(@rank)}
    </span>
    """
  end

  defp place_color(1), do: "bg-butter text-ink"
  defp place_color(2), do: "bg-lilac text-ink"
  defp place_color(3), do: "bg-blush text-ink"
  defp place_color(_), do: "bg-panel text-cream"

  @doc "1 -> \"1ST\", 2 -> \"2ND\" ... `nil` -> \"DNF\"."
  def ordinal(nil), do: "DNF"
  def ordinal(1), do: "1ST"
  def ordinal(2), do: "2ND"
  def ordinal(3), do: "3RD"
  def ordinal(n) when is_integer(n), do: "#{n}TH"

  @doc "The upright toilet roll, with its own sheet hanging down."
  attr :scale, :integer, default: 3
  attr :class, :any, default: nil
  attr :rest, :global

  def roll(assigns) do
    {w, h} = sprite_size(:roll, assigns.scale)
    assigns = assign(assigns, w: w, h: h)

    ~H"""
    <img
      src={~p"/images/tp/roll.png"}
      alt=""
      width={@w}
      height={@h}
      class={["px", @class]}
      {@rest}
    />
    """
  end

  @doc "A poop. `dnf` picks the darker one used for players who didn't finish."
  attr :scale, :integer, default: 4
  attr :dnf, :boolean, default: false
  attr :class, :any, default: nil
  attr :rest, :global

  def poop(assigns) do
    {w, h} = sprite_size(:poop, assigns.scale)
    assigns = assign(assigns, w: w, h: h)

    ~H"""
    <img
      src={if @dnf, do: ~p"/images/tp/poop-dnf.png", else: ~p"/images/tp/poop.png"}
      alt=""
      width={@w}
      height={@h}
      class={["px", @class]}
      {@rest}
    />
    """
  end

  @doc """
  A pixel torn paper edge, drawn in sprite pixels and stretched to `scale`.

  `side` is where the tear is: `left` / `right` edges are 2 x 18 sprite pixels
  and sit beside a sheet; `bottom` is 18 x 2 and sits under one. `fill` should
  match the sheet's paper colour.
  """
  attr :side, :string, values: ~w(left right bottom), required: true
  attr :scale, :integer, required: true
  attr :fill, :string, default: "#F4EBD8"
  attr :class, :any, default: nil
  attr :style, :string, default: nil

  def torn_edge(%{side: "bottom"} = assigns) do
    assigns = assign(assigns, ink: @edge_ink, paper: @edge_paper)

    ~H"""
    <svg
      class={["px absolute", @class]}
      viewBox="0 0 18 2"
      preserveAspectRatio="none"
      aria-hidden="true"
      style={"left: -#{@scale}px; top: 100%; width: #{18 * @scale}px; height: #{2 * @scale}px; #{@style}"}
    >
      <g transform="matrix(0 -1 1 0 0 2)">
        <path fill="#1E1A33" d={@ink} />
        <path fill={@fill} d={@paper} />
      </g>
    </svg>
    """
  end

  def torn_edge(assigns) do
    assigns = assign(assigns, ink: @edge_ink, paper: @edge_paper)

    ~H"""
    <svg
      class={["px absolute", @class]}
      viewBox="0 0 2 18"
      preserveAspectRatio="none"
      aria-hidden="true"
      style={"top: -#{@scale}px; width: #{2 * @scale}px; height: #{18 * @scale}px; #{side_style(@side, @scale)} #{@style}"}
    >
      <path fill="#1E1A33" d={@ink} />
      <path fill={@fill} d={@paper} />
    </svg>
    """
  end

  defp side_style("left", scale), do: "left: -#{2 * scale}px;"
  defp side_style("right", scale), do: "right: -#{2 * scale}px; transform: scaleX(-1);"

  @doc """
  Two-column layout for the account pages: a pixel title and a dark form
  panel on the left, the blank hanging roll on the right.
  """
  attr :title, :string, required: true
  slot :subtitle
  slot :inner_block, required: true

  def auth_shell(assigns) do
    ~H"""
    <div class="flex flex-1 flex-wrap items-center gap-16">
      <div class="flex min-w-[320px] flex-1 flex-col gap-[18px]">
        <.header_title>{@title}</.header_title>
        <p :if={@subtitle != []} class="m-0 max-w-[560px] text-[26px] leading-none text-mute">
          {render_slot(@subtitle)}
        </p>
        <.panel tag="div" class="flex max-w-[560px] flex-col gap-3.5 px-7 py-6">
          {render_slot(@inner_block)}
        </.panel>
      </div>
      <.hanging_roll class="hidden lg:block" />
    </div>
    """
  end

  @doc "A big gradient pixel page title."
  attr :class, :any, default: nil
  slot :inner_block, required: true

  def header_title(assigns) do
    ~H"""
    <h1 class={["grad m-0 font-pixel text-[40px] leading-[1.2] tracking-[3px]", @class]}>
      {render_slot(@inner_block)}
    </h1>
    """
  end

  @doc "Small print under a form: links to the other account pages."
  slot :inner_block, required: true

  def form_footer(assigns) do
    ~H"""
    <div class="flex flex-col gap-2 font-silk text-[13px] text-mute">
      {render_slot(@inner_block)}
    </div>
    """
  end

  @doc """
  The big hanging roll used on the home and account pages: the roll at 11x
  with three CSS sheets swaying under it. Pass `words` (up to three) to print
  on the sheets; the last one gets a blinking caret.
  """
  attr :words, :list, default: []
  attr :class, :any, default: nil

  def hanging_roll(assigns) do
    scale = 11
    {w, h} = sprite_size(:roll_hang, scale)

    sheets =
      [{141, "flex-end"}, {120, "center"}, {130, "center"}]
      |> Enum.with_index()
      |> Enum.map(fn {{height, align}, i} ->
        %{height: height, align: align, word: Enum.at(assigns.words, i), last: i == 2}
      end)

    assigns = assign(assigns, scale: scale, w: w, h: h, sheets: sheets)

    ~H"""
    <div aria-hidden="true" class={["relative h-[600px] w-[400px] shrink-0", @class]}>
      <img
        src={~p"/images/tp/roll-hang.png"}
        alt=""
        width={@w}
        height={@h}
        class="px absolute top-2.5 z-[2]"
        style={"left: #{div(400 - @w, 2)}px"}
      />
      <div
        class="sway absolute z-[1] flex flex-col"
        style={"left: #{div(400 - @w, 2) + 14 * @scale}px; top: #{10 + 11 * @scale}px; width: #{18 * @scale}px"}
      >
        <div
          :for={sheet <- @sheets}
          class={[
            "relative box-border flex justify-center border-x-[11px] border-ink",
            if(sheet.last,
              do: "bg-paper-hi text-[40px] text-ink",
              else: "bg-paper text-4xl text-lead"
            )
          ]}
          style={"height: #{sheet.height}px; align-items: #{sheet.align};#{if sheet.align == "flex-end", do: " padding-bottom: 22px;"}"}
        >
          <span :if={sheet.word}>{sheet.word}</span>
          <span :if={sheet.word && sheet.last} class="blink text-typo">_</span>
          <div
            :if={!sheet.last}
            class="absolute inset-x-0 bottom-0 h-[11px]"
            style="background: repeating-linear-gradient(90deg, #E2CFAF 0 11px, transparent 11px 22px)"
          >
          </div>
          <.torn_edge :if={sheet.last} side="bottom" scale={@scale} fill="#FFFDF7" />
        </div>
      </div>
    </div>
    """
  end
end
