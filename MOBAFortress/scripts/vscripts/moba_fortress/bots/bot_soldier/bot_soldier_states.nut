local me = self

local SOLDIER_ANIM_SPAWN = "Stand_LOSER"
local SOLDIER_ANIM_IDLE = "Stand_SECONDARY"
local SOLDIER_ANIM_RUN = "Run_SECONDARY"
local SOLDIER_ANIM_RATE = 1.0

class State
{
  tick = 0;
  name = "error";

  function Start() { }

  function ThinkInner()
  {
    try
    {
      Think();
    }
    catch(e)
    {
      // Report each distinct error once per bot instead of hiding it
      local errors = me.GetScriptScope().reportedErrors;
      local key = name + ": " + e;
      if (!(key in errors))
      {
        errors[key] <- true;
        printl("[MOBA] " + me + " state '" + name + "' error: " + e);
      }
    }
    tick++;
    if (tick == 1000)
      tick = 0;
  }

  function Think() { }
}

SpawnState <- class extends State
{
    name = "enter";

    function Think()
    {
        if (tick == 0)
        {
            me.ResetSequence(me.LookupSequence(SOLDIER_ANIM_SPAWN))
            me.SetPlaybackRate(SOLDIER_ANIM_RATE)
        }
        if (tick == 100)
        {
            me.GetScriptScope().SetState(me.GetScriptScope().RunState())
        }
    }
}

RunState <- class extends State
{
    runAnim = true;
    name = "run";

    function Start()
    {
        me.ResetSequence(me.LookupSequence(SOLDIER_ANIM_RUN));
        me.SetPlaybackRate(SOLDIER_ANIM_RATE);
    }

    function Think()
    {

      //Switch between moving animation and standing if we're moving or not
      if (!runAnim && me.GetLocomotionInterface().IsAttemptingToMove())
      {
          runAnim = true;
          me.SetSequence(me.LookupSequence(SOLDIER_ANIM_RUN));
          me.SetPlaybackRate(SOLDIER_ANIM_RATE);
      }
      if (runAnim && !me.GetLocomotionInterface().IsAttemptingToMove())
      {
          runAnim = false;
          me.SetSequence(me.LookupSequence(SOLDIER_ANIM_IDLE));
      }

      //Get player target
      local playerTarget = me.GetScriptScope().playerTarget;

      //We need a new path towards target every 100 ticks for performance reasons
      if (playerTarget && tick % 100 == 0)
          me.GetScriptScope().needsNewPath = true;

      //If we don't have a (living) target, go back to walking our lane
      if (!IsValidEnemyTarget(playerTarget, me))
      {
          me.GetScriptScope().playerTarget = null;
          me.GetScriptScope().SetState(me.GetScriptScope().PatrolState());
          return;
      }

      //If we need a new path, check every 10 ticks
      if (me.GetScriptScope().needsNewPath && tick % 10 == 0)
          me.GetScriptScope().SetNewPath(me.GetScriptScope().targetOrigin);
      me.GetScriptScope().MoveByCurrentPath();

      //In range with a clear shot? Stop and shoot
      if (tick % 10 == 0 && me.GetScriptScope().CanShoot(playerTarget))
          me.GetScriptScope().SetState(me.GetScriptScope().AttackState());
    }
}

// Stand still, face the target and fire the shotgun on a timer.
// Goes back to chasing if the target leaves range or line of sight.
AttackState <- class extends State
{
    name = "attack";

    function Start()
    {
        me.ResetSequence(me.LookupSequence(SOLDIER_ANIM_IDLE));
        me.SetPlaybackRate(SOLDIER_ANIM_RATE);
        local scope = me.GetScriptScope();
        local earliest = Time() + SOLDIER_FIRST_SHOT_DELAY;
        if (scope.nextFire < earliest)
            scope.nextFire = earliest;
    }

    function Think()
    {
        local scope = me.GetScriptScope();
        local target = scope.playerTarget;

        if (!IsValidEnemyTarget(target, me))
        {
            scope.playerTarget = null;
            scope.SetState(scope.PatrolState());
            return;
        }

        scope.FaceTowards(target.GetOrigin());

        //Every few ticks make sure we can still shoot it; otherwise chase
        if (tick % 10 == 0 && !scope.CanShoot(target))
        {
            scope.needsNewPath = true;
            scope.SetState(scope.RunState());
            return;
        }

        if (Time() >= scope.nextFire)
        {
            scope.FireShotgun(target);
            scope.nextFire = Time() + SOLDIER_FIRE_DELAY
                + RandomFloat(-SOLDIER_FIRE_DELAY_VARIANCE, SOLDIER_FIRE_DELAY_VARIANCE);
        }
    }
}

// Walk down our lane until something worth fighting shows up.
// Jungle minions (no lane) just stand at their camp.
PatrolState <- class extends State
{
    name = "patrol";
    walking = false;

    function Start()
    {
        walking = false;
        me.ResetSequence(me.LookupSequence(SOLDIER_ANIM_IDLE));
        me.SetPlaybackRate(SOLDIER_ANIM_RATE);
    }

    function Think()
    {
        local scope = me.GetScriptScope();
        if (scope.playerTarget)
        {
            scope.needsNewPath = true;
            scope.SetState(scope.RunState());
            return;
        }

        local moving = scope.MoveAlongLane(scope.moveSpeed);
        if (moving != walking)
        {
            walking = moving;
            me.ResetSequence(me.LookupSequence(moving ? SOLDIER_ANIM_RUN : SOLDIER_ANIM_IDLE));
            me.SetPlaybackRate(SOLDIER_ANIM_RATE);
        }
    }
}

DeathState <- class extends State
{
  name = "death";

  function Start()
  {
    local gibs = SpawnEntityFromTable("prop_dynamic",
    {
      model = me.GetModelName(),
      origin = me.GetOrigin(),
      angles = me.GetAbsAngles(),
      skin = me.GetSkin()
    })
  EntFireByHandle(gibs, "Break", null, 0, null, null);

    local index = nextbots.find(me);
    if (index != null)
      nextbots.remove(index);
    me.Kill();
  }

  function Think()
  {

  }
}

state <- SpawnState(); //Starting State

function SetState(newState)
{
    state = newState;
    newState.Start();
}