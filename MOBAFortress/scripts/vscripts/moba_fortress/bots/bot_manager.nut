// =====================================================================
//  Minion director - lane waves and jungle camps
//  Minions are base_boss nextbots, so they don't use player slots.
// ---------------------------------------------------------------------
//  Map setup the director expects:
//    minion_spawn_red_*   / minion_spawn_blu_*   lane spawn points
//    minion_spawn_*  (anything else)             jungle camp spawn points
//    minion_path_red_*_0  / minion_path_blu_*_0  first path_track of each lane
//  Parent each lane spawner to its lane's first path_track. If a spawner
//  has no parent, the director uses the nearest starting path instead.
// =====================================================================

if (!("MOBA_DEBUG" in getroottable()))
    ::MOBA_DEBUG <- false   // true = draw lane pairings and bot state text

// ------------------------------ Tuning --------------------------------
::MINION_FIRST_WAVE_DELAY <- 15.0   // seconds after round start
::MINION_WAVE_INTERVAL    <- 30.0
::MINIONS_PER_LANE        <- 4      // per lane spawner, per wave
::MINION_SPAWN_SPACING    <- 0.75   // seconds between minions within one wave
::MINION_MAX_ALIVE        <- 150    // hard cap on living minions
::MINION_GOLD             <- 25     // paid to the human who lands the killing blow
::JUNGLE_RESPAWN_TIME     <- 60.0   // camp respawn after its minion dies
::JUNGLE_LEASH_RANGE      <- 900.0  // jungle minions give up the chase past this distance from camp

::MINION_TYPES <- {
    soldier = {
        script = "moba_fortress/bots/bot_soldier/bot_soldier.nut",
        think  = "SoldierThink",
        model  = SOLDIER_MODEL,
        health = 250,
        scale  = 1.0,
        speed  = 300.0,
    },
}
::LANE_MINION_TYPE   <- "soldier"
::JUNGLE_MINION_TYPE <- "soldier"

IncludeScript("moba_fortress/entities.nut")

// ----------------------------- Director -------------------------------
::MinionDirector <- {
    queue    = [],    // pending spawns: { time, spawner, team, path, type }
    nextWave = 0.0,
    wave     = 0,
    counter  = 0,     // for unique minion names
    camps    = {},    // jungle spawner -> { minion, respawnAt }
    thinker  = null,
}

// Finds the lane a spawner belongs to: its parent path_track, else the nearest starting path
::FindLanePathFor <- function(spawner, paths)
{
    local parent = spawner.GetMoveParent()
    if (parent != null && paths.find(parent) != null)
        return parent

    local best = null, bestDist = 0.0
    foreach (path in paths)
    {
        local dist = (path.GetOrigin() - spawner.GetOrigin()).Length()
        if (best == null || dist < bestDist)
        {
            best = path
            bestDist = dist
        }
    }
    if (best == null)
        printl("[MOBA] No starting path found for " + spawner.GetName())
    return best
}

::SpawnMinion <- function(spawner, team, lanePath, typeName)
{
    if (spawner == null || !spawner.IsValid())
        return null
    if (nextbots.len() >= MINION_MAX_ALIVE)
        return null

    local type = MINION_TYPES[typeName]
    local teamTag = (team == TF_TEAM_RED) ? "red" : (team == TF_TEAM_BLU) ? "blu" : "jungle"

    local minion = SpawnEntityFromTable("base_boss",
    {
        targetname    = format("minion_%s_%s_%d", teamTag, typeName, ++MinionDirector.counter),
        origin        = spawner.GetOrigin(),
        angles        = spawner.GetAbsAngles(),
        TeamNum       = team,
        health        = type.health,
        speed         = type.speed,
        playbackrate  = 1.0,
        vscripts      = type.script,
        thinkfunction = type.think,
    })

    minion.SetModelSimple(type.model)
    minion.SetModelScale(type.scale, 0.0)
    minion.SetMaxHealth(type.health)
    minion.SetHealth(type.health)
    minion.SetSkin(team == TF_TEAM_BLU ? 1 : 0)
    if (team == TF_TEAM_NEU)
        SetEntityColor(minion, 55, 255, 35, 255) // TODO: proper jungle skins

    local scope = minion.GetScriptScope()
    scope.lanePath  <- lanePath
    scope.laneNode  <- lanePath
    scope.moveSpeed <- type.speed
    scope.homePos   <- spawner.GetOrigin()

    nextbots.append(minion)
    return minion
}

::QueueMinionWave <- function()
{
    local d = MinionDirector
    local now = Time()
    d.wave++

    local lanes = []
    foreach (spawner in red_minion_spawners)
        lanes.append({ spawner = spawner, team = TF_TEAM_RED, path = FindLanePathFor(spawner, red_minion_startingpaths) })
    foreach (spawner in blu_minion_spawners)
        lanes.append({ spawner = spawner, team = TF_TEAM_BLU, path = FindLanePathFor(spawner, blu_minion_startingpaths) })

    // Interleave lanes so every lane gets its first minion at the same moment
    for (local i = 0; i < MINIONS_PER_LANE; i++)
        foreach (lane in lanes)
            d.queue.append({ time = now + i * MINION_SPAWN_SPACING, spawner = lane.spawner,
                             team = lane.team, path = lane.path, type = LANE_MINION_TYPE })

    if (MOBA_DEBUG) printl("[MOBA] Wave " + d.wave + ": " + (lanes.len() * MINIONS_PER_LANE) + " minions queued")
}

::UpdateJungleCamps <- function(now)
{
    local d = MinionDirector
    foreach (spawner in neutral_minion_spawners)
    {
        if (!spawner.IsValid())
            continue
        if (!(spawner in d.camps))
            d.camps[spawner] <- { minion = null, respawnAt = d.nextWave }   // first camps appear with wave 1

        local camp = d.camps[spawner]
        if (camp.minion != null)
        {
            if (camp.minion.IsValid() && camp.minion.GetHealth() > 0)
                continue
            camp.minion = null                                   // it just died
            camp.respawnAt = now + JUNGLE_RESPAWN_TIME
        }
        if (now >= camp.respawnAt)
            camp.minion = SpawnMinion(spawner, TF_TEAM_NEU, null, JUNGLE_MINION_TYPE)
    }
}

::MinionDirectorThink <- function()
{
    local d = MinionDirector
    local now = Time()

    if (now >= d.nextWave)
    {
        QueueMinionWave()
        d.nextWave = now + MINION_WAVE_INTERVAL
    }

    while (d.queue.len() > 0 && d.queue[0].time <= now)
    {
        local job = d.queue.remove(0)
        SpawnMinion(job.spawner, job.team, job.path, job.type)
    }

    UpdateJungleCamps(now)
    return 0.1
}

// Call on round start (safe to call again; it resets everything)
::StartMinionWaves <- function()
{
    // Map entities are recreated on round restart, so gather them fresh
    ::red_minion_spawners <- []
    ::blu_minion_spawners <- []
    ::neutral_minion_spawners <- []
    ::red_minion_startingpaths <- []
    ::blu_minion_startingpaths <- []
    ::neutral_minion_startingpaths <- []
    GetAllMinionSpawners()
    GetAllMinionStartingPaths()
    if (MOBA_DEBUG) DebugDrawPathPairs()

    ::nextbots <- nextbots.filter(@(i, bot) bot != null && bot.IsValid())

    local d = MinionDirector
    d.queue.clear()
    d.camps.clear()
    d.wave = 0
    d.nextWave = Time() + MINION_FIRST_WAVE_DELAY

    if (d.thinker == null || !d.thinker.IsValid())
    {
        d.thinker = SpawnEntityFromTable("info_target", { targetname = "moba_minion_director" })
        d.thinker.ValidateScriptScope()
        d.thinker.GetScriptScope().DirectorThink <- @() ::MinionDirectorThink()
        AddThinkToEnt(d.thinker, "DirectorThink")
    }

    printl("[MOBA] Minion director started: " + red_minion_spawners.len() + " RED lanes, "
        + blu_minion_spawners.len() + " BLU lanes, " + neutral_minion_spawners.len() + " jungle camps")
}

// Called from npc_hurt when a minion takes a killing blow
::OnMinionKilled <- function(minion, killer)
{
    local scope = minion.GetScriptScope()
    if (scope != null)
    {
        if ("dead" in scope) return      // several hits in one tick
        scope.dead <- true
    }

    NetProps.SetPropInt(minion, "m_takedamage", 1)  // DAMAGE_EVENTS_ONLY: no further damage

    // Parented props (like the soldier's shotgun) aren't removed with the minion
    if (scope != null && ("weaponProp" in scope) && scope.weaponProp != null && scope.weaponProp.IsValid())
        scope.weaponProp.Kill()

    // Gibs instead of a body
    local gibs = SpawnEntityFromTable("prop_dynamic",
    {
        model      = minion.GetModelName(),
        origin     = minion.GetOrigin(),
        angles     = minion.GetAbsAngles(),
        skin       = minion.GetSkin(),
        modelscale = minion.GetModelScale(),
    })
    EntFireByHandle(gibs, "Break", null, 0, null, null)

    local index = nextbots.find(minion)
    if (index != null)
        nextbots.remove(index)

    if (killer != null && !IsPlayerABot(killer))
        killer.AddCurrency(MINION_GOLD)

    minion.Kill()
}
