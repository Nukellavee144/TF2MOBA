::world <- Entities.FindByClassname(null,"worldspawn")

::g_kill_pay <- 10000   // TODO: test value - set the real kill reward
::g_assist_pay <- 50

// Matches TF_CLASS_* order (1 = Scout ... 9 = Engineer)
::BOT_CLASS_NAMES <- ["SCOUT", "SNIPER", "SOLDIER", "DEMO", "MEDIC", "HEAVY", "PYRO", "SPY", "ENGINEER"]

IncludeScript("moba_fortress/__nukelib/util.nut")
IncludeScript("moba_fortress/config.nut")
IncludeScript("moba_fortress/tower.nut")
IncludeScript("moba_fortress/bots/bot_manager.nut")
//IncludeScript("moba_fortress/minionClasses.nut")

//We use money in this gamemode as progression
GameModeUsesCurrency()
GameModeUsesUpgrades()
ForceEnableUpgrades(2)

// IncludeScript("moba_fortress/entities.nut")
// IncludeScript("moba_fortress/bots/bot_manager.nut")

::robotify <- function()
{
    if (!self) return

    //if (RandomInt(0, 2) == 0) self.AddBotTag("giant")
    local giantOrSmall = self.HasBotTag("giant") ? "GIANT_" : ""
    local className = BOT_CLASS_NAMES[self.GetPlayerClass() - 1]

    local modelName = format("%s%s_MODEL", giantOrSmall, className)
    self.SetCustomModelWithClassAnimations(getroottable()[modelName])

    self.SetModelScale( self.HasBotTag("giant") ? 1.75 : 1 , 0)

    //Add giant idle sound effects
    if (self.HasBotTag("giant"))
    {
        local soundName = getroottable()[format("GIANT_%s_SOUND_LOOP", className)]
        if (soundName != "") //Some giants have no loop sound
        {
            EmitSoundEx({
                sound_name = soundName,
                channel = 4, //Body
                volume = 0.4, // 0-1
                entity = self,
                speaker_entity = self,
                flags = 1
            })
        }
    }

    //Set Bot Player Name
    local teamName = self.GetTeam() == 2 ? "Red" : "Blue"
    local loadoutName = "$LoadoutName$"
    local botName = format("%s %s", teamName, loadoutName)
    SetFakeClientConVarValue(self, "name", botName.tostring()) //Set my name

    NetProps.SetPropIntArray(self, "m_iAmmo", 0, 3) //Remove bots metal TODO: Bots currently drop an ammo box that has 5 metal in it. Find way to stop metalbox entirely

    RemoveAllButOneWeaponSlot(self, 1) //Set weapon

    self.AddCustomAttribute("voice pitch scale", 0, -1)                         //No voice TODO: Get robot voices working. Do this via soundscript

    self.AddCustomAttribute("mod weapon blocks healing", 1 , -1)                //No healing
    self.AddCustomAttribute("crit mod disabled", 1, -1)                         //No Random Crits
    self.AddCustomAttribute("no crit boost", 1, -1)                             //No given crits either such as intel capture crits or first blood

    local footStepID = self.HasBotTag("giant") ? 3 : 2                          //2 for small bot steps. 3 for big bot steps.
    if (self.GetPlayerClass() == 5) footStepID = 0                              //Medics have wheels so no footstep sounds
    self.AddCustomAttribute("override footstep sound set", footStepID, -1)

    //self.AddCustomAttribute("airblast vulnerability multiplier", 0.5, -1)     //Disallow Pyros from just displacing us easily

    if (self.HasBotTag("jungle")) SetEntityColor(self, 55, 255, 35, 255)        //If we're a Jungle mob, turn us green. TODO: Create proper green team skins

    // if (self.GetPlayerClass() == 3)
    // {
    //     GivePlayerWeapon(self, "tf_weapon_particle_cannon", 441)
    //     self.AddCustomAttribute("Projectile speed decreased", 0.5, -1)
    // }
}

// Event handlers live in their own table. Re-running this script replaces the table,
// and the old one is dropped, so its handlers stop firing (no ClearGameEventCallbacks needed,
// which would also wipe every other script's handlers).
::MobaFortressEvents <- {

    OnGameEvent_player_spawn = function(params)
    {
        local player = GetPlayerFromUserID(params.userid)
        if (player == null) return

        if (IsPlayerABot(player)) EntFireByHandle(player, "CallScriptFunction", "robotify", -1, null, null)
    }

    OnGameEvent_player_death = function(params)
    {
        local victim    = GetPlayerFromUserID(params.userid)
        local attacker  = GetPlayerFromUserID(params.attacker)
        local assister  = GetPlayerFromUserID(params.assister)
        if (victim == null) return

        // Remove the weapon this player dropped (it spawns a moment after the death event)
        EntFireByHandle(victim, "RunScriptCode", "RemoveDroppedWeaponsOf(self)", 0.0, null, null)

        if (IsPlayerABot(victim))
        {
            // Spawn fancy gibs instead of a ragdoll
            local gibs = SpawnEntityFromTable("prop_dynamic",
            {
                model      = victim.GetModelName(),
                origin     = victim.GetOrigin(),
                angles     = victim.GetAbsAngles(),
                skin       = victim.GetSkin(),
                modelscale = victim.GetModelScale(),
            })
            EntFireByHandle(gibs, "Break", null, 0, null, null)

            StopGiantSoundLoop(victim)

            // Hide the body by removing the ragdoll, never the player entity itself
            EntFireByHandle(victim, "RunScriptCode", "HideRagdollOf(self)", 0.0, null, null)
        }

        PayForKill(attacker, assister, victim)
    }

    OnGameEvent_player_disconnect = function(params)
    {
        local player = GetPlayerFromUserID(params.userid)
        if (player == null) return

        if (IsPlayerABot(player) && player.HasBotTag("giant")) StopGiantSoundLoop(player)
    }

    OnGameEvent_npc_hurt = function(params)
    {
        local ent = EntIndexToHScript(params.entindex)
        if (ent == null) return
        local lethal = (ent.GetHealth() - params.damageamount) <= 0

        //If the NPC hurt was a tower that's about to die
        if (HasTowerScript(ent))
        {
            if (lethal) ent.GetScriptScope().my_tower.OnKilled() // OnKilled only runs once per tower
            return
        }

        if (IsMinion(ent))
        {
            local attacker = GetPlayerFromUserID(params.attacker_player)
            if (lethal)
            {
                OnMinionKilled(ent, attacker) // gibs, gold for the last hit, cleanup
                return
            }
            //Jungle minions fight back against whoever hit them
            if (ent.GetTeam() == TF_TEAM_NEU && attacker != null)
            {
                local scope = ent.GetScriptScope()
                if (scope != null) scope.aggroTarget <- attacker
            }
        }
    }

    OnGameEvent_teamplay_round_start = function(params)
    {
        StartMinionWaves()
    }
}

::HideRagdollOf <- function(player)
{
    if (player == null || !player.IsValid()) return
    local ragdoll = NetProps.GetPropEntity(player, "m_hRagdoll")
    if (ragdoll != null && ragdoll.IsValid()) ragdoll.Kill()
}

::RemoveDroppedWeaponsOf <- function(player)
{
    if (player == null || !player.IsValid()) return
    for (local weapon; weapon = Entities.FindByClassname(weapon, "tf_dropped_weapon");)
    {
        // Dropped weapons keep the dead player as their owner
        if (weapon.GetOwner() == player || NetProps.GetPropEntity(weapon, "m_hOwnerEntity") == player)
            weapon.Destroy()
    }
}

::PayForKill <- function(attacker, assister, victim)
{
    local debug = false
    if (attacker == null || attacker == victim) return //No pay for world kills or suicides
    if (IsPlayerABot(attacker)) return //Don't pay out for bot kills

    if (debug) printl("Paying player " + attacker + " $" + g_kill_pay)
    attacker.AddCurrency(g_kill_pay)

    if (assister != null && !IsPlayerABot(assister)) //Only pay humans
    {
        if (assister.GetPlayerClass() == TF_CLASS_MEDIC) //Medics get full pay for assists
        {
            if (debug) printl("Awarded ASSISTER with " + " $" + g_kill_pay)
            assister.AddCurrency(g_kill_pay)
        }
        else
        {
            if (debug) printl("Awarded ASSISTER with " + " $" + g_assist_pay)
            assister.AddCurrency(g_assist_pay)
        }
    }
}

::StopGiantSoundLoop <- function(bot)
{
    //Mute giant bot looping sounds
    if (bot == null || !bot.IsValid() || !bot.HasBotTag("giant")) return

    local soundName = getroottable()[format("GIANT_%s_SOUND_LOOP", BOT_CLASS_NAMES[bot.GetPlayerClass() - 1])]
    if (soundName == "") return

    EmitSoundEx({
        sound_name = soundName,
        channel = 4, //Body
        volume = 0.1, // 0-1
        entity = bot,
        speaker_entity = bot,
        flags = 4 // SND_STOP
    })
}

__CollectGameEventCallbacks(::MobaFortressEvents)

StartMinionWaves()
