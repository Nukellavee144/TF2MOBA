// Soldier minion shotgun. Runs in the bot's own scope (self = the base_boss).
// Tuning lives in moba_fortress/config.nut (SOLDIER_*).

MASK_SHOT_PELLET <- 1174421507   // MASK_SHOT: world, props, NPCs, player hitboxes
MASK_LOS_ONLY    <- 16449        // CONTENTS_SOLID | CONTENTS_MOVEABLE | CONTENTS_BLOCKLOS (world only)

nextFire <- 0.0

// Shotgun in the soldier's hands (bonemerged onto the robot model)
weaponProp <- SpawnEntityFromTable("prop_dynamic",
{
    model = SOLDIER_WEAPON_MODEL,
    origin = self.GetOrigin(),
    solid = 0,
    DisableBoneFollowers = 1,
    disableshadows = 1,
})
weaponProp.AcceptInput("SetParent", "!activator", self, self)
NetProps.SetPropInt(weaponProp, "m_fEffects", 1 | 128)   // EF_BONEMERGE | EF_BONEMERGE_FASTCULL
weaponProp.SetSkin(self.GetTeam() == TF_TEAM_BLU ? 1 : 0)
muzzleAttachment <- weaponProp.LookupAttachment("muzzle")

function GetEyePos()
{
    return self.GetOrigin() + Vector(0, 0, SOLDIER_EYE_HEIGHT * self.GetModelScale());
}

// Clear line of sight through the world (other bots don't block it)
function HasLineOfSight(target)
{
    local trace = { start = GetEyePos(), end = target.GetCenter(), mask = MASK_LOS_ONLY, ignore = self };
    TraceLineEx(trace);
    return !trace.hit;
}

function CanShoot(target)
{
    return (target.GetCenter() - self.GetCenter()).Length() <= SOLDIER_ATTACK_RANGE && HasLineOfSight(target);
}

// TF2-style shotgun falloff: 150% point blank -> 100% at 512 -> 50% at 1024+
function ShotgunFalloff(dist)
{
    if (dist <= 512.0)
        return 1.5 - 0.5 * (dist / 512.0);
    return clamp(1.0 - 0.5 * ((dist - 512.0) / 512.0), 0.5, 1.0);
}

function GetMuzzlePos(eye, aim)
{
    if (muzzleAttachment > 0 && weaponProp != null && weaponProp.IsValid())
    {
        local pos = weaponProp.GetAttachmentOrigin(muzzleAttachment);
        if ((pos - eye).Length() < 120.0) // bonemerge not resolved yet -> attachment can be junk
            return pos;
    }
    return eye + aim * 30.0;
}

function DirToAngles(dir)
{
    local pitch = -asin(clamp(dir.z, -1.0, 1.0)) * 57.2958;
    local yaw = atan2(dir.y, dir.x) * 57.2958;
    return Vector(pitch, yaw, 0.0);
}

function SpawnTracer(from, to)
{
    local endPoint = SpawnEntityFromTable("info_target", { origin = to, spawnflags = 1 }); // 1 = sent to clients
    local tracer = SpawnEntityFromTable("info_particle_system",
    {
        effect_name  = (self.GetTeam() == TF_TEAM_BLU) ? SOLDIER_TRACER_BLU : SOLDIER_TRACER_RED,
        origin       = from,
        start_active = 0,
    });
    NetProps.SetPropEntityArray(tracer, "m_hControlPointEnts", endPoint, 0);
    EntFireByHandle(tracer, "Start", "", 0.0, null, null);
    EntFireByHandle(tracer, "Kill", "", 0.5, null, null);
    EntFireByHandle(endPoint, "Kill", "", 0.5, null, null);
}

function IsShootable(ent)
{
    if (!IsValidEnemyTarget(ent, self))
        return false;
    // Lane minions don't shoot jungle camps (jungle minions can shoot anyone who aggroed them)
    return !(ent.GetTeam() == TF_TEAM_NEU && self.GetTeam() != TF_TEAM_NEU);
}

function FireShotgun(target)
{
    local eye = GetEyePos();
    local aim = target.GetCenter() - eye;
    aim.Norm();
    local right = aim.Cross(Vector(0, 0, 1));
    right.Norm();
    local up = right.Cross(aim);
    local muzzle = GetMuzzlePos(eye, aim);

    self.EmitSound(SOLDIER_SHOOT_SOUND);
    DispatchParticleEffect(SOLDIER_MUZZLE_FLASH, muzzle, DirToAngles(aim));

    // Pellets that hit the same target are combined into one damage event
    local hits = {};
    for (local i = 0; i < SOLDIER_PELLETS; i++)
    {
        local x = RandomFloat(-0.5, 0.5) + RandomFloat(-0.5, 0.5);
        local y = RandomFloat(-0.5, 0.5) + RandomFloat(-0.5, 0.5);
        local dir = aim + right * (SOLDIER_SPREAD * x) + up * (SOLDIER_SPREAD * y);
        dir.Norm();

        local trace = { start = eye, end = eye + dir * (SOLDIER_ATTACK_RANGE * 1.5), mask = MASK_SHOT_PELLET, ignore = self };
        TraceLineEx(trace);

        if (i < SOLDIER_TRACERS_PER_SHOT)
            SpawnTracer(muzzle, trace.pos);

        if (!trace.hit || !("enthit" in trace) || trace.enthit == null)
            continue;
        local ent = trace.enthit;
        if (!IsShootable(ent))
            continue;

        local damage = SOLDIER_PELLET_DAMAGE * ShotgunFalloff((trace.pos - eye).Length());
        if (ent in hits)
            hits[ent].damage += damage;
        else
            hits[ent] <- { damage = damage, pos = trace.pos, normal = ("plane_normal" in trace) ? trace.plane_normal : aim * -1.0 };
    }

    foreach (ent, hit in hits)
    {
        if (!ent.IsValid())
            continue;
        if (ent.IsPlayer())
        {
            if (!ent.InCond(TF_COND_DISGUISED))
                ent.EmitSound(FLESH_IMPACT_SOUND);
        }
        else
        {
            ent.EmitSound(BOT_IMPACT_SOUND);
            DispatchParticleEffect(BOT_IMPACT_PARTICLE, hit.pos, DirToAngles(hit.normal));
        }
        ent.TakeDamageCustom(self, self, null, aim * (hit.damage * 30.0), hit.pos, hit.damage,
            DMG_BULLET, TF_DMG_CUSTOM_NONE);
    }
}
