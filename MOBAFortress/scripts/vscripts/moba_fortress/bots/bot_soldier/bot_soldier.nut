reportedErrors <- {}; // used by State.ThinkInner to print each error once
IncludeScript("moba_fortress/bots/bot_soldier/bot_soldier_states.nut");
IncludeScript("moba_fortress/bots/bot_nav.nut");
IncludeScript("moba_fortress/bots/bot_target.nut");
IncludeScript("moba_fortress/bots/bot_soldier/bot_soldier_weapon.nut");

self.KeyValueFromFloat("speed", 300);
EntFireByHandle(self, "SetStepHeight", "1", -1, null, null);
SetPropVector(self, "m_vecViewOffset", Vector(0, 0, 70));

playerTarget <- null
targetOrigin <- Vector()   // last known position of playerTarget
moveTarget <- null
lanePath <- null    // set by the minion director: first path_track of our lane
laneNode <- null    // the path_track we're walking toward (keeps progress while we fight)
moveSpeed <- 300.0
homePos <- self.GetOrigin()
aggroTarget <- null // jungle minions only fight whoever attacked them
stuckTicks <- 0;
targetTicks <- 0;

function SoldierThink()
{
    state.ThinkInner()
    self.StudioFrameAdvance()

    try
    {
      if (targetTicks++ > 66)
      {
        targetTicks = 0;
        LookForTarget();
      }
      if (playerTarget && playerTarget.IsValid())
        targetOrigin = playerTarget.GetOrigin();
    }
    catch(e)
    {
      local key = "target: " + e;
      if (!(key in reportedErrors))
      {
        reportedErrors[key] <- true;
        printl("[MOBA] " + self + " targeting error: " + e);
      }
    }

    if (MOBA_DEBUG)
    {
        DebugDrawText(self.GetCenter() + self.GetUpVector()*50, "State: " + state.name, false, FrameTime() * 2.0)
        DebugDrawText(self.GetCenter() + self.GetUpVector()*70, "Target: " + playerTarget, false, FrameTime() * 2.0)
    }
    return -1
}