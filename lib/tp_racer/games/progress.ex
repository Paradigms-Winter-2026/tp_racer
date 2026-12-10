# Quick tests:
#
# docker compose up -d
# docker compose exec web iex -S mix
#
# TpRacer.Games.Progress.Test.run()
#
# docker compose down

defmodule TpRacer.Games.Progress do
  @moduledoc """
  Typing state of a player per round

  * Keystroke is a character added to input, backspace is free
    but retyping a char counts again; sort of penalty
  * Typing a space submits a word e.g. like monkeytype: a wrong word still
    advances instead of trapping the player, counted as an error. So
    `characters_typed` alone doesn't say how much of it was correct -
    `stats/1` uses `errors` for that.
  """

  defstruct words: [],
            word_index: 0,
            input: "",
            characters_typed: 0,
            errors: 0,
            started_at: nil,
            finished_at: nil

  @doc "Creates progress for set of `words`, accepting input from `started_at` onward"
  def new(words, started_at) when words != [] do
    %__MODULE__{words: words, started_at: started_at}
  end

  @doc "Get current word to type, or `nil` if done"
  def current_word(%__MODULE__{} = progress) do
    Enum.at(progress.words, progress.word_index)
  end

  @doc "Returns `true` if all words are typed"
  def finished?(%__MODULE__{finished_at: finished_at}), do: finished_at != nil

  # `now` is a parameter so I can control the clock to test
  @doc "Applies latest value of the text input and returns new progress"
  def input(progress, value, now \\ System.system_time(:millisecond))

  # Ignore input after finishing so stats can't change.
  def input(%__MODULE__{finished_at: finished_at} = progress, _value, _now)
      when finished_at != nil,
      do: progress

  # Keep the text during the countdown so nobody gets a head start, but
  # don't credit it: store it as-is so the first real `type/2` call after
  # start sees it as the existing prefix instead of brand new keystrokes.
  def input(%__MODULE__{started_at: started_at} = progress, value, now)
      when now < started_at,
      do: %{progress | input: value}

  def input(%__MODULE__{} = progress, value, now) do
    if String.ends_with?(value, " ") do
      # A space submits the current word
      progress
      |> type(String.trim_trailing(value, " "))
      |> submit_word(now)
    else
      # The last word has no space after it, so check for a finish here
      progress
      |> type(value)
      |> maybe_finish(now)
    end
  end

  @doc "Return stats for a finished round, otherwise `nil`"
  def stats(%__MODULE__{finished_at: nil}), do: nil

  def stats(%__MODULE__{} = progress) do
    play_ms = max(progress.finished_at - progress.started_at, 1)
    minutes = play_ms / 60_000
    # A wrong word still advances (see `submit_word/2`), so finishing never
    # guarantees every character typed was correct: base wpm/accuracy on
    # what was actually typed correctly, not on the target text's length.
    correct = max(progress.characters_typed - progress.errors, 0)

    %{
      play_ms: play_ms,
      characters_typed: progress.characters_typed,
      errors: progress.errors,
      raw_wpm: progress.characters_typed / 5 / minutes,
      wpm: correct / 5 / minutes,
      accuracy: correct * 100 / max(progress.characters_typed, 1)
    }
  end

  # Counts only the characters added since the last input, comparing each
  # against the target word at the same position.
  defp type(progress, value) do
    target = progress |> current_word() |> String.graphemes()
    typed = String.graphemes(value)
    kept = common_prefix_length(String.graphemes(progress.input), typed)

    errors =
      typed
      |> Enum.drop(kept)
      |> Enum.with_index(kept)
      |> Enum.count(fn {char, idx} -> Enum.at(target, idx) != char end)

    %{
      progress
      | input: value,
        characters_typed: progress.characters_typed + length(typed) - kept,
        errors: progress.errors + errors
    }
  end

  defp submit_word(progress, now) do
    # The space itself is a keystroke: credit it, and as an error if the
    # word was wrong. Either way move on to the next word (or finish) so a
    # wrong word never traps the player - matches monkeytype.
    progress =
      if progress.input == current_word(progress) do
        %{progress | characters_typed: progress.characters_typed + 1}
      else
        %{progress | characters_typed: progress.characters_typed + 1, errors: progress.errors + 1}
      end

    if last_word?(progress) do
      finish(progress, now)
    else
      %{progress | word_index: progress.word_index + 1, input: ""}
    end
  end

  defp maybe_finish(progress, now) do
    if last_word?(progress) and progress.input == current_word(progress) do
      finish(progress, now)
    else
      progress
    end
  end

  defp finish(progress, now) do
    %{progress | word_index: length(progress.words), input: "", finished_at: now}
  end

  defp last_word?(progress), do: progress.word_index == length(progress.words) - 1

  defp common_prefix_length(left, right) do
    left
    |> Enum.zip(right)
    |> Enum.take_while(fn {a, b} -> a == b end)
    |> length()
  end
end

defmodule TpRacer.Games.Progress.Test do
  @moduledoc false

  alias TpRacer.Games.Progress

  def run do
    # typo then space, should move on to "there" (not get trapped) with errors recorded
    p = ["hi", "there"] |> Progress.new(0) |> Progress.input("hx", 0) |> Progress.input("hx ", 0)
    IO.inspect({p.word_index, p.errors}, label: "typo")

    # correct word, should move to "there"
    p = ["hi", "there"] |> Progress.new(0) |> Progress.input("hi ", 0)
    IO.inspect(Progress.current_word(p), label: "next word")

    # backspace shouldn't count
    p = ["hi"] |> Progress.new(0) |> Progress.input("hx", 0) |> Progress.input("h", 0)
    IO.inspect(p.characters_typed, label: "typed")

    # typing before start should do nothing
    p = Progress.new(["hi"], 1_000)
    IO.inspect(Progress.input(p, "h", 0) == p, label: "countdown ignored")

    # 6 seconds for "hi yo", should be 10 wpm
    p =
      ["hi", "yo"]
      |> Progress.new(0)
      |> Progress.input("hi ", 6_000)
      |> Progress.input("yo", 6_000)

    IO.inspect(Progress.stats(p), label: "stats")

    :ok
  end
end
