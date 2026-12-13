// Target selection for MOBA bots.
// "playerTarget" can be any valid enemy: player, minion, tower or building.

BOT_VISION_RANGE <- 1500.0      // won't pick targets farther than this
BOT_RETARGET_RANGE <- 400.0     // if our path to the target is long, switch to something this close

function LookForTarget()
{
    //If we do not have a target, it's dead/invalid, or we have no path to it, find a new one
    if (!IsValidEnemyTarget(playerTarget, self) || pathFailed)
    {
        SetNewTarget(PickTarget(BOT_VISION_RANGE));
        return;
    }

    //Our current target is far away by path; prefer something nearby if there is one
    if (pathDistance > 800)
    {
        local nearby = PickTarget(BOT_RETARGET_RANGE);
        if (nearby)
            SetNewTarget(nearby);
    }
}

function SetNewTarget(target)
{
    playerTarget = IsValidEnemyTarget(target, self) ? target : null;
    if (playerTarget)
        targetOrigin = playerTarget.GetOrigin();
}

// Every enemy entity a bot could attack
function GetEnemyCandidates()
{
    local list = [];
    foreach (player in GetAlivePlayers())
        list.push(player);
    for (local ent; ent = Entities.FindByName(ent, "minion*");)
        list.push(ent);
    for (local ent; ent = Entities.FindByName(ent, "tower_*");)
        list.push(ent);
    for (local ent; ent = Entities.FindByClassname(ent, "obj_*");)
        list.push(ent);
    return list;
}

// Highest-priority valid enemy within range (closest wins ties)
function PickTarget(range)
{
    local myPos = self.GetCenter();
    local best = null;
    local bestDist = range;
    foreach (ent in GetEnemyCandidates())
    {
        if (ent == self || !IsValidEnemyTarget(ent, self))
            continue;
        local dist = (ent.GetCenter() - myPos).Length();
        if (dist > range)
            continue;
        if (best == null)
        {
            best = ent;
            bestDist = dist;
            continue;
        }
        local preferred = GetTargetPriority(best, ent);
        if (preferred == ent && preferred != best)
        {
            best = ent;
            bestDist = dist;
        }
        else if (dist < bestDist && GetTargetPriority(ent, best) == ent)
        {
            // Same priority class (neither beats the other) - take the closer one
            best = ent;
            bestDist = dist;
        }
    }
    return best;
}

// Like PickTarget, but only targets we can actually see
function PickTargetInSight(range)
{
    local eyes = self.EyePosition();
    local best = null;
    local bestDist = range;
    foreach (ent in GetEnemyCandidates())
    {
        if (ent == self || !IsValidEnemyTarget(ent, self))
            continue;
        local dist = (ent.GetCenter() - eyes).Length();
        if (dist > bestDist)
            continue;
        if (TraceLine(eyes, ent.GetCenter(), self) > 0.95)
        {
            best = ent;
            bestDist = dist;
        }
    }
    return best;
}
