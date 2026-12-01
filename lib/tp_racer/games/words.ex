# Internal testing stuff:
#
# docker compose up -d
# docker compose exec web mix deps.get               # may need this
# docker compose exec web iex -S mix
#
# alias TpRacer.Games.Words
# Words.bank_size()                                  # 314
# Words.random(10)                                   # 10 random words
# Words.character_count(["hello", "from", "hell"])   # 15 w/ spaces
#
# docker compose down

defmodule TpRacer.Games.Words do
  @moduledoc """
  Word bank

  Selects words from a static file of words.
  """

  @path Path.expand("../../../priv/words/english.txt", __DIR__)
  # recompile on file change
  @external_resource @path

  @bank @path
        |> File.read!()
        |> String.split("\n")
        |> Enum.map(&String.trim/1)
        |> Enum.reject(&(&1 == ""))
        |> Enum.uniq()
        |> List.to_tuple()

  @doc "Returns `count` random words, doesnt repeat twice in a row"
  def random(count) when is_integer(count) and count > 0 do
    Stream.repeatedly(&pick/0)
    |> Stream.dedup()
    |> Enum.take(count)
  end

  @doc "Returns the number of words in the bank."
  def bank_size, do: tuple_size(@bank)

  @doc "Returns the characters including spaces for a given set of `words`"
  def character_count(words) do
    words
    |> Enum.join(" ")
    |> String.length()
  end

  defp pick do
    elem(@bank, :rand.uniform(tuple_size(@bank)) - 1)
  end
end
