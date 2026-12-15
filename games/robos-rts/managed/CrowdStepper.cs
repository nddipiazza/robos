using System;
using System.Collections.Generic;
using Godot;
using UnitArray = Godot.Collections.Array;
using UnitDictionary = Godot.Collections.Dictionary;

namespace Starfall.Managed;

// The public method names match the GDScript benchmark's backend interface.
public partial class CrowdStepper : RefCounted
{
    private const float WalkCellSize = 8;
    private const double WalkCellClearance = 2;
    private const double ContactSlop = 0.008;

    private readonly CrowdGrid _grid = new();
    private readonly List<CrowdActor> _actors = new();
    private readonly Dictionary<Vector2I, bool> _openCells = new();
    private Callable _openCell, _groundClip, _airClip, _blocked, _clearLine, _moveSpeed;
    private UnitDictionary _footprints = null!;
    private long _terrainEpoch = -1, _tick;
    private double _dt;
    private int _count;
    private bool _coop, _navigationDirty;

    public void configure(Callable openCell, Callable groundClip, Callable airClip, Callable blocked,
        Callable clearLine, Callable moveSpeed)
    {
        _openCell = openCell;
        _groundClip = groundClip;
        _airClip = airClip;
        _blocked = blocked;
        _clearLine = clearLine;
        _moveSpeed = moveSpeed;
    }

    public bool step(UnitArray tags, UnitDictionary units, UnitDictionary mineralWalkers, UnitDictionary footprints,
        long tick, double dt, bool coop, bool ladder, long terrainEpoch, bool navigationDirty)
    {
        _tick = tick;
        _dt = dt;
        _coop = coop;
        _navigationDirty = navigationDirty;
        _footprints = footprints;
        if (_terrainEpoch != terrainEpoch)
        {
            _terrainEpoch = terrainEpoch;
            _openCells.Clear();
        }

        if (!Snapshot(tags, units, mineralWalkers, ladder))
            return false;

        // Keep moves private until both passes finish. Scripted interactions
        // can then hand this entire tick back to the reference solver.
        for (int i = 0; i < _count; i++)
        {
            var actor = _actors[i];
            if (actor.CanSteer && !Steer(actor))
                return false;
        }

        for (int i = 0; i < _count; i++)
        {
            var actor = _actors[i];
            if (actor.CanContact)
                ResolveContacts(actor);
        }

        for (int i = 0; i < _count; i++)
        {
            var actor = _actors[i];
            if (actor.Moved)
                actor.Unit[Key.Pos] = actor.Position;
            if (actor.VelocityChanged)
                actor.Unit[Key.Vel] = actor.Velocity;
            if (actor.SteerChanged)
                actor.Unit[Key.MarchSteer] = actor.Steer;
            if (actor.Pushed)
                actor.Unit[Key.PushedTimer] = 0.35;
            if (actor.ClearPath)
                actor.Unit[Key.Path].AsGodotArray().Clear();
        }

        return true;
    }

    private bool Snapshot(UnitArray tags, UnitDictionary units, UnitDictionary mineralWalkers, bool ladder)
    {
        _grid.Clear();
        int count = 0;
        int tagCount = tags.Count;
        for (int i = 0; i < tagCount; i++)
        {
            var tag = tags[i];
            if (!units.TryGetValue(tag, out var value) || value.VariantType != Variant.Type.Dictionary)
                continue;
            var unit = value.AsGodotDictionary();
            if (unit.ContainsKey(Key.ConstructionHop))
                return false;
            if (unit.ContainsKey(Key.ConstructionRoof) || ReadBool(unit, Key.RoadVehicle))
                continue;

            bool airborne = unit[Key.FlightHeight].AsDouble() > 0;
            bool structure = unit[Key.Structure].AsBool();
            if (structure && !airborne && !ReadBool(unit, Key.Uprooted))
                continue;

            bool buried = ReadBool(unit, Key.Burrowed);
            if (unit.ContainsKey(Key.ChokeYield) ||
                (ladder && !airborne && !buried && unit[Key.Attributes].AsGodotArray().Contains(Key.Massive)))
                return false;

            bool nonblocking = ReadBool(unit, Key.Nonblocking);
            bool burrowMobile = ReadBool(unit, Key.BurrowMobile);
            var orders = unit[Key.Orders].AsGodotArray();
            bool ordersEmpty = orders.Count == 0;
            bool marching = !airborne && !nonblocking && !ordersEmpty &&
                orders[0].AsGodotDictionary().ContainsKey(Key.MarchLane);
            var kind = unit[Key.UnitType].AsStringName();
            if (count == _actors.Count)
                _actors.Add(new CrowdActor());

            var actor = _actors[count];
            actor.Unit = unit;
            actor.Tag = tag.AsInt64();
            actor.Position = unit[Key.Pos].AsVector2();
            actor.Velocity = unit[Key.Vel].AsVector2();
            actor.Radius = unit[Key.Radius].AsDouble();
            actor.Speed = unit[Key.Speed].AsDouble();
            actor.Owner = unit[Key.Owner].AsInt32();
            actor.PushPriority = unit[Key.PushPriority].AsInt32();
            actor.Immobile = unit[Key.Immobile].AsBool();
            actor.Stunned = unit.TryGetValue(Key.Stun, out var until) && until.AsInt64() > _tick;
            actor.CliffWalk = ReadBool(unit, Key.CliffWalk);
            actor.Idle = unit[Key.AttackState].AsStringName() == Key.Idle;
            actor.OrdersEmpty = ordersEmpty;
            actor.BuildSiteYield = unit.ContainsKey(Key.BuildSiteYield);
            actor.CanSteer = !actor.Immobile && !actor.Stunned && !ReadBool(unit, Key.Gas);
            actor.CanContact = !nonblocking && (!buried || burrowMobile);
            actor.EffectOnly = kind == Key.Nova || kind == Key.Shade;
            actor.Flags = (airborne ? BodyFlags.Airborne : 0) |
                (structure ? BodyFlags.Structure : 0) |
                (unit[Key.Walkable].AsBool() ? BodyFlags.Walkable : 0) |
                (buried ? BodyFlags.Burrowed : 0) |
                (burrowMobile ? BodyFlags.BurrowMobile : 0) |
                (mineralWalkers.ContainsKey(tag) ? BodyFlags.MineralWalker : 0) |
                (marching ? BodyFlags.Marching : 0);
            actor.Queried = actor.Moved = actor.VelocityChanged = actor.SteerChanged = actor.Pushed = actor.ClearPath = false;
            actor.Neighbors.Clear();
            if (!nonblocking)
                _grid.Add(actor, count);
            count++;
        }
        _count = count;
        _grid.Sort();
        return true;
    }

    private bool OpenAt(Vector2 position, double radius) =>
        radius <= WalkCellClearance && !_navigationDirty && CellOpen(WalkCell(position));

    private bool CellOpen(Vector2I cell)
    {
        if (_footprints.ContainsKey(cell))
            return false;
        if (!_openCells.TryGetValue(cell, out bool open))
        {
            open = _openCell.Call(cell).AsBool();
            _openCells.Add(cell, open);
        }
        return open;
    }

    private void Move(CrowdActor actor, Vector2 target)
    {
        if (actor.Stunned)
            return;
        if (actor.Has(BodyFlags.Airborne))
            target = _airClip.Call(target, actor.Radius).AsVector2();
        else if (WalkCell(actor.Position) != WalkCell(target) || !OpenAt(target, actor.Radius))
            target = _groundClip.Call(target, actor.Radius, actor.CliffWalk, actor.Position).AsVector2();

        if (target != actor.Position)
        {
            actor.Position = target;
            actor.Moved = true;
        }
    }

    private bool ShouldYield(CrowdActor actor, CrowdActor other, Vector2 direction, Vector2 across)
    {
        if (direction.Dot(Normalized(other.Position - actor.Position)) < 0.65)
            return false;
        if (!other.OrdersEmpty &&
            (other.Velocity.Dot(direction) >= -0.25 ||
                (MathF.Abs(direction.X) >= MathF.Abs(direction.Y) ? direction.X : direction.Y) < 0))
            return false;

        var midpoint = (actor.Position + other.Position) * 0.5f;
        var side = across * (float)(actor.Radius + other.Radius + 0.6);
        var first = midpoint + side;
        var second = midpoint - side;
        return !OpenAt(first, other.Radius) && !OpenAt(second, other.Radius) &&
            _blocked.Call(first, other.Radius, other.CliffWalk).AsBool() &&
            _blocked.Call(second, other.Radius, other.CliffWalk).AsBool();
    }

    private bool Steer(CrowdActor actor)
    {
        var position = actor.Position;
        var desired = actor.Velocity;
        if (actor.EffectOnly)
        {
            Move(actor, position + desired * (float)_dt);
            return true;
        }

        bool dense = actor.Has(BodyFlags.Marching);
        double desiredSquared = desired.LengthSquared();
        bool moving = desiredSquared > 0.05;
        bool sampleSteer = !dense || _tick % CrowdGrid.SteerTicks == actor.Tag % CrowdGrid.SteerTicks;
        bool sampleContacts = !dense || (_tick + actor.Tag) % CrowdGrid.ContactTicks == 0;
        bool steerNow = moving && sampleSteer;
        if (sampleSteer || sampleContacts)
            _grid.Find(actor, steerNow ? (dense ? 1.55 : 2.0) : CrowdGrid.ContactScale, _tick);
        actor.Queried = true;

        var force = Vector2.Zero;
        if (moving && !sampleSteer && actor.Unit.TryGetValue(Key.MarchSteer, out var cached))
            force = cached.AsVector2();
        if (steerNow)
        {
            var direction = Normalized(desired);
            var across = direction.Orthogonal();
            bool canYield = !actor.Has(BodyFlags.Airborne) &&
                (dense || _tick % 4 == actor.Tag % 4) && !actor.BuildSiteYield;
            bool alliedCoop = dense && _coop && IsAlliedSeat(actor.Owner);
            foreach (var other in actor.Neighbors)
            {
                var delta = position - other.Position;
                double minimum = actor.Radius + other.Radius;
                double distanceSquared = delta.LengthSquared();
                if (distanceSquared >= 4.0 * minimum * minimum)
                    continue;

                bool sameOwner = actor.Owner == other.Owner;
                bool inFormation = dense && other.Has(BodyFlags.Marching) &&
                    (sameOwner || (alliedCoop && IsAlliedSeat(other.Owner)));
                bool flows = inFormation && other.Velocity.Dot(direction) > 0.8 * other.Velocity.Length() &&
                    other.Velocity.LengthSquared() > 0.05;
                if (canYield && sameOwner && !flows && !other.BuildSiteYield && other.Idle &&
                    !other.Immobile && ShouldYield(actor, other, direction, across))
                    return false;

                double comfort = minimum * (flows ? 1.1 : 1.55);
                if (distanceSquared >= comfort * comfort)
                    continue;

                double distance = Math.Sqrt(distanceSquared);
                var normal = distance >= 0.001 ? delta / (float)distance
                    : Vector2.Right.Rotated((float)((actor.Tag * 73 % 360) * Math.PI / 180.0));
                if (flows)
                    normal = across * normal.Dot(across);
                force += normal * (float)((comfort - distance) / comfort) * (float)actor.Speed * 0.85f;

                if (sameOwner && distance < minimum * 1.25 && other.OrdersEmpty && other.Idle &&
                    !other.Immobile && actor.PushPriority >= other.PushPriority)
                {
                    var perpendicular = across.Dot(other.Position - position) < 0 ? -across : across;
                    var push = Normalized(perpendicular * 0.75f - normal * 0.25f);
                    Move(other, other.Position + push * (float)actor.Speed * (float)_dt * 0.9f);
                    other.Pushed = true;
                }
            }
            if (dense)
            {
                actor.Steer = force;
                actor.SteerChanged = true;
            }
        }

        var velocity = desired + force;
        if (!force.IsZeroApprox())
        {
            double speed = dense ? 0.0 : _moveSpeed.Call(actor.Unit, position).AsDouble();
            double maxSquared = dense ? desiredSquared : speed * speed;
            if (maxSquared > 0 && velocity.LengthSquared() > maxSquared)
                velocity = Normalized(velocity) * (float)Math.Sqrt(maxSquared);
        }

        if (velocity.LengthSquared() > 0.001)
            Move(actor, position + velocity * (float)_dt);
        actor.VelocityChanged = velocity != actor.Velocity;
        actor.Velocity = velocity;

        if (!actor.Has(BodyFlags.Airborne) && moving && _tick % 16 == actor.Tag % 16)
        {
            double minimum = actor.Speed * _dt * 0.2;
            if (position.DistanceSquaredTo(actor.Position) < minimum * minimum)
            {
                var path = actor.Unit[Key.Path].AsGodotArray();
                if (path.Count > 0 && !_blocked.Call(actor.Position, actor.Radius, actor.CliffWalk).AsBool() &&
                    !_clearLine.Call(actor.Position, path[0], actor.Radius, actor.CliffWalk).AsBool())
                    actor.ClearPath = true;
            }
        }

        return true;
    }

    private void ResolveContacts(CrowdActor actor)
    {
        if (!actor.Queried)
            _grid.Find(actor, CrowdGrid.ContactScale, _tick);

        bool marching = actor.Has(BodyFlags.Marching);
        bool alliedCoop = marching && _coop && IsAlliedSeat(actor.Owner);
        foreach (var other in actor.Neighbors)
        {
            bool otherMarches = other.Has(BodyFlags.Marching);
            if (other.Tag < actor.Tag && (marching || !otherMarches || CrowdGrid.SamplesContacts(other.Tag, _tick)))
                continue;

            var diff = actor.Position - other.Position;
            double distanceSquared = diff.LengthSquared();
            double radiusSum = actor.Radius + other.Radius;
            double minimum = radiusSum * CrowdGrid.ContactScale;
            if (distanceSquared >= minimum * minimum)
                continue;

            if (marching && otherMarches && (actor.Owner == other.Owner || (alliedCoop && IsAlliedSeat(other.Owner))))
            {
                minimum = radiusSum * 0.78;
                double limit = minimum - ContactSlop;
                if (distanceSquared >= limit * limit)
                    continue;
            }

            if (actor.Immobile && other.Immobile)
                continue;
            double distance = Math.Sqrt(distanceSquared);
            var normal = distance > 0.001 ? diff / (float)distance : Vector2.Right;
            var correction = normal * (float)(minimum - distance);
            if (other.Immobile)
                Move(actor, actor.Position + correction);
            else if (actor.Immobile)
                Move(other, other.Position - correction);
            else
            {
                Move(actor, actor.Position + correction * 0.5f);
                Move(other, other.Position - correction * 0.5f);
            }
        }
    }

    private static Vector2 Normalized(Vector2 value)
    {
        float lengthSquared = value.LengthSquared();
        return lengthSquared == 0 ? Vector2.Zero : value / MathF.Sqrt(lengthSquared);
    }

    private static bool IsAlliedSeat(int owner) => owner is 1 or 2;

    private static Vector2I WalkCell(Vector2 position) => (Vector2I)(position / WalkCellSize).Floor();

    private static bool ReadBool(UnitDictionary unit, Variant key) =>
        unit.TryGetValue(key, out var value) && value.AsBool();

    private static class Key
    {
        public static readonly Variant Pos = Name("pos"), Vel = Name("vel"), Radius = Name("radius"),
            Speed = Name("speed"), Owner = Name("owner"), FlightHeight = Name("flight_height"),
            Structure = Name("is_structure"), Walkable = Name("is_walkable_structure"),
            Burrowed = Name("burrowed"), BurrowMobile = Name("burrow_mobile"), Uprooted = Name("crawler_uprooted"),
            Orders = Name("orders"), MarchLane = Name("_march_lane"), MarchSteer = Name("_march_steer"),
            Immobile = Name("is_immobile"), Stun = Name("vaelis_stun_until"), Gas = Name("gas_extracting"),
            Nonblocking = Name("nonblocking"), RoadVehicle = Name("campaign_road_vehicle"),
            ConstructionHop = Name("construction_hop"), ConstructionRoof = Name("construction_roof_tag"),
            UnitType = Name("unit_type"), BuildSiteYield = Name("build_site_yield"), ChokeYield = Name("choke_yield"),
            CliffWalk = Name("cliff_walk"), Attributes = Name("attributes"), Massive = Name("Massive"),
            AttackState = Name("attack_state"), PushPriority = Name("push_priority"), Path = Name("path"),
            PushedTimer = Name("pushed_timer");

        public static readonly StringName Idle = new("idle"), Nova = new("rift_nova"), Shade = new("mirage_shade");

        private static Variant Name(string value) => new StringName(value);
    }
}
