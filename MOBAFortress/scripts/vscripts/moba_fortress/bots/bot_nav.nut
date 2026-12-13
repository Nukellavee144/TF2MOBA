currentPath <- [];
pathLen <- 0;
pathNum <- 0;
pathDistance <- 9999;
pathFailed <- true;
needsNewPath <- true;
isCloseToTarget <- false;

function MoveByCurrentPath(speed = 321)
{
    if (!isCloseToTarget && (pathLen == 0 || pathNum >= pathLen))
        return;

    local targetPos = isCloseToTarget && playerTarget ? targetOrigin : currentPath[pathNum];
    local dist = (targetPos - self.GetOrigin()).Length2D();

    if (dist < 125.0 && ++pathNum >= pathLen)
    {
        pathLen = 0;
        needsNewPath = true;
    }

    //If we aren't close to our target, move to it
    if (!isCloseToTarget || dist > 125)
    {
        self.GetLocomotionInterface().SetDesiredSpeed(speed);
        self.GetLocomotionInterface().Approach(targetPos, 1.0)
    }

    FaceTowards(targetPos);
}

// Smoothly turn to face a position
function FaceTowards(pos)
{
    local forward = self.GetForwardVector();
    local targetVector = pos - self.GetOrigin();
    targetVector.Norm();
    local deltaVector = targetVector - forward;
    deltaVector.z = 0;
    self.SetForwardVector(forward + deltaVector * 0.1);
}

// ---------------- Lane following ----------------
// Cheap on purpose: minions walk straight lines between the lane's path_tracks
// (no navmesh query), so place path_tracks along walkable lines.
LANE_NODE_REACHED <- 80.0;

function GetNextPathNode(node)
{
    local next = null;
    try { next = NetProps.GetPropEntity(node, "m_pnext"); } catch (e) {}
    if (next == null || !next.IsValid())
    {
        local targetName = "";
        try { targetName = NetProps.GetPropString(node, "m_target"); } catch (e) {}
        if (targetName != null && targetName != "")
            next = Entities.FindByName(null, targetName);
    }
    return (next == node) ? null : next;
}

// Walks toward the current lane node. Returns false when standing still
// (end of the lane). Jungle minions have no lane and walk back to their camp instead.
function MoveAlongLane(speed = 300)
{
    if (lanePath == null)
        return WalkTo(homePos, speed, 64.0);

    if (laneNode == null || !laneNode.IsValid())
        return false;

    local pos = laneNode.GetOrigin();
    if ((pos - self.GetOrigin()).Length2D() < LANE_NODE_REACHED)
    {
        laneNode = GetNextPathNode(laneNode);
        if (laneNode == null)
            return false;
        pos = laneNode.GetOrigin();
    }

    return WalkTo(pos, speed, 0.0);
}

// Straight-line walk. Returns false once within stopDist.
function WalkTo(pos, speed, stopDist)
{
    if (stopDist > 0.0 && (pos - self.GetOrigin()).Length2D() < stopDist)
        return false;
    local loco = self.GetLocomotionInterface();
    loco.SetDesiredSpeed(speed);
    loco.Approach(pos, 1.0);
    FaceTowards(pos);
    return true;
}

function SetStraightPath(endPos)
{
    endPos += Vector(0, 0, 12);
    local myPos = self.GetOrigin() + Vector(0, 0, 12);

    currentPath = [endPos];
    pathNum = 0;
    pathLen = 1;
    needsNewPath = false;
}

function SetNewPath(endPos)
{
    local myPos = self.GetOrigin() + Vector(0, 0, 12);

    if (playerTarget)
    {
        local targetPos = targetOrigin + Vector(0, 0, 12);
        local deltaVector = myPos - targetPos;
        local distance = deltaVector.Norm();
        isCloseToTarget = distance < 250 && TraceLine(myPos, targetPos, self) > 0.95;
        if (isCloseToTarget)
            return;
    }
    else
        isCloseToTarget = false;
    pathFailed = false;
    endPos += Vector(0, 0, 12);

    local myArea = NavMesh.GetNavArea(myPos, 512);
    local endArea = NavMesh.GetNavArea(endPos, 512);
    if (!myArea)
        myArea = NavMesh.GetNearestNavArea(myPos, 512, false, true);
    if (!endArea)
        endArea = NavMesh.GetNearestNavArea(endPos, 512, false, true);

    local result = {};
    NavMesh.GetNavAreasFromBuildPath(myArea, endArea, endPos, 0, 5, false, result);

    local path = [endPos];
    local len = result.len();
    local newDistance = -10;
    local lastPos = endPos;
    for (local i = 1; i < len; i++)
    {
        local resultPos = result["area"+i].GetCenter();
        local deltaVector = lastPos - resultPos;
        if (deltaVector.z < -80)
        {
            currentPath = [endPos];
            pathNum = 0;
            pathLen = 0;
            needsNewPath = true;
            pathDistance = -10;
            pathFailed = true;
            return;
        }
        newDistance += deltaVector.Length2D();
        lastPos = resultPos;
        path.push(resultPos);
    }
    path.reverse();

    currentPath = path;
    pathNum = 0;
    pathLen = len;
    needsNewPath = len == 0;
    pathDistance = newDistance;

    if (len == 0)
    {
        pathFailed = true;
        pathDistance = 9999;
    }
}