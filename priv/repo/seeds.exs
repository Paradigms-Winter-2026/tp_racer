# Script for populating the database. You can run it as:
#
#     mix run priv/repo/seeds.exs
#
# (with Docker: `docker compose exec web mix run priv/repo/seeds.exs`)
#
# It creates a handful of fake players and games so pages like the
# leaderboard have something to show in development. Running it again
# does nothing if the seed players already exist.

alias TpRacer.Accounts
alias TpRacer.Accounts.User
alias TpRacer.Games.Game
alias TpRacer.Games.GamePlayer
alias TpRacer.Repo

# Each fake player: username, typical WPM, typical accuracy (%).
players = [
  {"speedy", 140, 97},
  {"keyclacker", 125, 95},
  {"homerow", 110, 99},
  {"qwerty_queen", 100, 96},
  {"typo_king", 95, 86},
  {"steady_eddie", 80, 98},
  {"slowpoke", 55, 93},
  {"newbie", 40, 90}
]

if Repo.get_by(User, username: "speedy") do
  IO.puts("Seed players already exist, skipping.")
else
  # Fixed seed so everyone on the team gets the same data.
  :rand.seed(:exsss, {1, 2, 3})

  users =
    for {username, wpm, accuracy} <- players do
      {:ok, user} =
        Accounts.register_user(%{email: "#{username}@example.com", username: username})

      {user, wpm, accuracy}
    end

  for _ <- 1..40 do
    word_count = Enum.random([10, 25, 50])
    character_count = word_count * 5 + Enum.random(-10..10)

    game =
      Repo.insert!(%Game{
        word_count: word_count,
        character_count: character_count,
        start_time:
          DateTime.utc_now()
          |> DateTime.add(-Enum.random(0..(30 * 24 * 3600)))
      })

    # 1 to 4 players per game, each with a bit of random variation.
    # About 1 in 10 players doesn't finish (all stats null).
    results =
      users
      |> Enum.take_random(Enum.random(1..4))
      |> Enum.map(fn {user, wpm, accuracy} ->
        if :rand.uniform(10) == 1 do
          {user, nil}
        else
          game_wpm = max(wpm + Enum.random(-15..15), 10)
          game_accuracy = min(accuracy + Enum.random(-4..2), 100)

          {user,
           %{
             play_ms: round(character_count * 12_000 / game_wpm),
             characters_typed: round(character_count * 100 / game_accuracy)
           }}
        end
      end)

    # Finishers are ranked by time; fastest is 1st.
    rankings =
      results
      |> Enum.reject(fn {_user, stats} -> is_nil(stats) end)
      |> Enum.sort_by(fn {_user, stats} -> stats.play_ms end)
      |> Enum.with_index(1)
      |> Map.new(fn {{user, _stats}, rank} -> {user.id, rank} end)

    for {user, stats} <- results do
      Repo.insert!(%GamePlayer{
        game_id: game.id,
        user_id: user.id,
        play_ms: stats && stats.play_ms,
        characters_typed: stats && stats.characters_typed,
        ranking: rankings[user.id]
      })
    end
  end

  IO.puts("Seeded #{length(players)} players and 40 games.")
end
