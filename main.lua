return function(mod)
    -- ============================================================
    -- CONFIGURABLE OPTIONS
    -- ============================================================
    mod.options:define(
        {
            {
                key = "mode",
                label = "EXP SHARE MODE",
                type = "choice",
                default = "full_team",
                choices = {
                    {"FULL TEAM", "full_team"},
                    {"PARTICIPANTS ONLY", "participants"},
                    {"NON-FAINTED TEAM", "alive_team"}
                }
            },
            {
                key = "multiplier",
                label = "EXP MULTIPLIER",
                type = "number",
                default = 1.0,
                min = 0.1,
                max = 10.0,
                step = 0.1
            },
            {
                key = "leader_bonus",
                label = "LEAD POKÉMON BONUS",
                type = "toggle",
                default = false
            },
            {
                key = "split_penalty",
                label = "SPLIT AMONG RECIPIENTS",
                type = "toggle",
                default = true
            },
            {
                key = "debug_logs",
                label = "SHOW CONSOLE LOGS",
                type = "toggle",
                default = true
            }
        }
    )

    -- Battle state
    local battleState = {}

    -- Logging helper

    local function logInfo(fmt, ...)
        if mod.options:get("debug_logs") then
            print(string.format("[ExpShare] " .. fmt, ...))
        end
    end

    -- Eligibility helper

    local function shouldReceiveExp(mon, mode, participants)
        if not mon or not mon.species then
            return false
        end
        if mon.hp and mon.hp <= 0 and mode == "alive_team" then
            return false
        end
        if mode == "participants" then
            return participants[mon] == true
        end
        return true
    end

    local scheduleSharedExp

    -- ============================================================
    -- GLOBAL EXP MULTIPLIER HOOK
    -- ============================================================
    mod.hooks:wrap(
        "exp.gain",
        function(nextFn, ctx)
            local gained = nextFn(ctx)
            local mult = mod.options:get("multiplier") or 1.0
            return math.floor(gained * mult)
        end
    )

    -- ============================================================
    -- BATTLE EVENTS
    -- ============================================================

    mod.events:on(
        "battle.started",
        function(ev)
            battleState = {
                participants = {},
                isTrainer = false,
                game = ev.battle and ev.battle.game,
                battle = ev.battle,
                processedEnemies = {}
            }

            if ev.battle then
                battleState.isTrainer = (ev.battle.kind == "trainer")
                ev.battle.leveledUp = ev.battle.leveledUp or {}
                if ev.battle.player and ev.battle.player.mon then
                    battleState.participants[ev.battle.player.mon] = true
                end
                logInfo("Battle started (%s).", battleState.isTrainer and "Trainer" or "Wild")
            end
        end
    )

    mod.events:on(
        "battle.battler_switched",
        function(ev)
            if ev.battle and ev.battler and ev.battler.isPlayer and ev.battler.mon then
                battleState.participants[ev.battler.mon] = true
                logInfo("Active Pokémon switch registered.")
            end
        end
    )

    mod.hooks:wrap(
        "battle.damage",
        function(next, ctx)
            local damage, info = next(ctx)
            if ctx.attacker and ctx.attacker.isPlayer and ctx.attacker.mon then
                battleState.participants[ctx.attacker.mon] = true
            end
            return damage, info
        end
    )

    mod.events:on(
        "battle.fainted",
        function(ev)
            if not ev.battler or not ev.battle then
                return
            end

            if ev.battler.isPlayer then
                if battleState.participants and ev.battler.mon then
                    if mod.options:get("mode") == "alive_team" then
                        battleState.participants[ev.battler.mon] = nil
                    end
                end
            else
                local enemyMon = ev.battler.mon
                local battle = ev.battle
                local enemyDef = ev.battler.def

                if enemyMon and enemyDef and not battleState.processedEnemies[enemyMon] then
                    battleState.processedEnemies[enemyMon] = true
                    local enemyLevel = enemyMon.level or 1
                    logInfo("Enemy fainted: %s (Level %d)", tostring(enemyMon.species), enemyLevel)
                    scheduleSharedExp(battle, enemyDef, enemyLevel)
                end
            end
        end
    )

    mod.events:on(
        "battle.ended",
        function(ev)
            logInfo("Battle ended.")
            battleState = {}
        end
    )

    -- ============================================================
    -- MAIN FUNCTION: Schedule EXP, UI, Moves, and Evolutions
    -- ============================================================

    scheduleSharedExp = function(battle, enemyDef, enemyLevel)
        if not battle or not battle.game or not battle.game.save then
            return
        end

        local mode = mod.options:get("mode")
        local leaderBonus = mod.options:get("leader_bonus")
        local splitPenalty = mod.options:get("split_penalty")

        local party = battle.game.save.party
        local data = battle.game.data
        local Experience = require("src.battle.Experience")
        local Strings = require("src.core.Strings")
        local Growth = require("src.pokemon.Growth")
        local Stats = require("src.pokemon.Stats")

        local recipients = {}
        for i, mon in ipairs(party) do
            if mon and mon.species then
                local include = shouldReceiveExp(mon, mode, battleState.participants)
                if include and not battleState.participants[mon] then
                    table.insert(recipients, {mon = mon, slot = i, isLeader = (i == 1)})
                end
            end
        end

        if #recipients == 0 then
            logInfo("No bench recipients.")
            return
        end

        logInfo("Distributing EXP to %d bench Pokémon...", #recipients)

        for _, rec in ipairs(recipients) do
            local numParticipants = splitPenalty and #recipients or 1

            local levels, gained =
                Experience.apply(
                data,
                rec.mon,
                enemyDef,
                enemyLevel,
                battleState.isTrainer,
                numParticipants,
                rec.mon.traded
            )

            -- Apply extra bonus for first Pokémon if active
            if leaderBonus and rec.isLeader then
                local bonusExp = math.floor(gained * 0.5)
                if bonusExp > 0 then
                    rec.mon.exp = rec.mon.exp + bonusExp
                    gained = gained + bonusExp

                    local speciesDef = data.pokemon[rec.mon.species]
                    local cap = (data.constants and data.constants.levelCap) or 100
                    local newLevel = Growth.levelForExp(speciesDef.growthRate, rec.mon.exp, cap, data.growth_rates)

                    while rec.mon.level < math.min(newLevel, cap) do
                        rec.mon.level = rec.mon.level + 1
                        local oldStats = rec.mon.stats
                        rec.mon.stats = Stats.calc(speciesDef, rec.mon.level, rec.mon.dvs, rec.mon.statExp)
                        if oldStats and rec.mon.stats then
                            rec.mon.hp =
                                math.min(rec.mon.stats.hp, rec.mon.hp + math.max(0, rec.mon.stats.hp - oldStats.hp))
                        end
                        table.insert(levels, rec.mon.level)
                    end
                end
            end

            -- DIRECT EVOLUTION REGISTRATION FOR EVOLUTION.CHECKPARTY
            if #levels > 0 then
                rec.mon.leveledUp = true
                battle.leveledUp = battle.leveledUp or {}
                battle.leveledUp[rec.mon] = true
            end

            local speciesDef = data.pokemon[rec.mon.species]
            local name = rec.mon.nickname or (speciesDef and speciesDef.name) or rec.mon.species

            logInfo("-> %s (Slot %d) +%d EXP.", name, rec.slot, gained)

            -- 1. EXP Message
            local expText =
                rec.mon.traded and Strings("%s gained\na boosted\n%d EXP. Points!", name, gained) or
                Strings("%s gained\n%d EXP. Points!", name, gained)

            battle:sayNext(expText)

            -- 2. Process level ups, animations, and move learning
            for _, lv in ipairs(levels) do
                logInfo("   %s leveled up to level %d!", name, lv)

                pcall(
                    function()
                        require("src.world.PikachuFollower").modifyHappiness(battle.game.save, "LEVELUP", rec.mon)
                    end
                )

                battle:sayNext(Strings("%s grew\nto level %d!", name, lv))

                battle:uiNext(
                    function()
                        pcall(
                            function()
                                require("src.core.Sound").play(battle.game.data, "Level_Up")
                            end
                        )
                        return battle.StatBox.new(battle.game, rec.mon)
                    end
                )

                if battle.player and rec.mon == battle.player.mon then
                    battle:drainNext()
                end

                -- Move Learning (Guarantees prompt if mon knows 4 moves)
                local movesToLearn = Experience.movesLearnedAt(speciesDef, lv)
                if movesToLearn then
                    for _, moveId in ipairs(movesToLearn) do
                        logInfo("   %s trying to learn: %s", name, tostring(moveId))
                        battle:learnMove(rec.mon, moveId)
                    end
                end
            end
        end
    end
end
