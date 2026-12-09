# tests:
#
# docker compose up -d
# docker compose exec web iex -S mix
#
# TpRacer.Games.InviteCode.Test.run()
#
# docker compose down

defmodule TpRacer.Games.InviteCode do
  @moduledoc """
  Short room codes that players share with friends (e.g. `/rooms/K7PQ2M`).

  The alphabet leaves out characters that are easy to confuse (0/O, 1/I/L).
  """

  @alphabet ~c"ABCDEFGHJKMNPQRSTUVWXYZ23456789"
  @length 6

  @doc "Returns a new random invite code"
  def generate do
    for _ <- 1..@length, into: "", do: <<Enum.random(@alphabet)>>
  end

  @doc "Trims and upper-cases user input so `\" k7pq2m \"` matches `\"K7PQ2M\"`"
  def normalize(code) when is_binary(code) do
    code
    |> String.trim()
    |> String.upcase()
  end

  @doc "Returns `true` when `code` could have been produced by `generate/0`."
  def valid?(code) when is_binary(code) do
    byte_size(code) == @length and
      code |> String.to_charlist() |> Enum.all?(&(&1 in @alphabet))
  end

  def valid?(_code), do: false
end

defmodule TpRacer.Games.InviteCode.Test do
  @moduledoc false

  alias TpRacer.Games.InviteCode

  def run do
    IO.inspect(InviteCode.generate(), label: "generated 1")
    IO.inspect(InviteCode.generate(), label: "generated 2")
    IO.inspect(InviteCode.generate(), label: "generated 3")

    junk = "   k7pq2m "
    IO.inspect(InviteCode.normalize(junk), label: "normalized")

    a = InviteCode.generate()
    b = InviteCode.normalize(junk)
    # too long
    c = "abc2xyz"

    IO.inspect(InviteCode.valid?(a), label: "#{a}  valid?")
    IO.inspect(InviteCode.valid?(b), label: "#{b}  valid?")
    IO.inspect(InviteCode.valid?(c), label: "#{c} valid?")
    # No 0s or Os
    IO.inspect(InviteCode.valid?("K7PQ2O"), label: "K7PQ2O  valid?")

    :ok
  end
end
