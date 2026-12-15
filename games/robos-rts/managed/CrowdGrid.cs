using System;
using System.Collections.Generic;
using Godot;
using UnitDictionary = Godot.Collections.Dictionary;

namespace Starfall.Managed;

[Flags]
internal enum BodyFlags
{
    Airborne = 1 << 0,
    Structure = 1 << 1,
    Walkable = 1 << 2,
    Burrowed = 1 << 3,
    BurrowMobile = 1 << 4,
    MineralWalker = 1 << 5,
    Marching = 1 << 6,
    Nonblocking = 1 << 7,
    Immobile = 1 << 8,
    Stunned = 1 << 9,
    CliffWalk = 1 << 10,
    Idle = 1 << 11,
    OrdersEmpty = 1 << 12,
    BuildSiteYield = 1 << 13,
    Gas = 1 << 14,
    EffectOnly = 1 << 15,
    HasPath = 1 << 16,
}

internal sealed class CrowdActor
{
    public UnitDictionary Unit = null!;
    public readonly List<CrowdActor> Neighbors = new();
    public long Tag;
    public BodyFlags Flags;
    public double Radius, Speed;
    public int Owner, PushPriority;
    public Vector2 Position, Velocity, Steer, PathHead;
    public bool Immobile, Stunned, CliffWalk, Idle, OrdersEmpty, BuildSiteYield;
    public bool CanSteer, CanContact, EffectOnly;
    public bool Queried, Moved, VelocityChanged, SteerChanged, Pushed, ClearPath;

    public bool Has(BodyFlags flag) => (Flags & flag) != 0;
}

internal sealed class CrowdGrid
{
    public const double ContactScale = 0.92;
    public const int SteerTicks = 6;
    public const int ContactTicks = 3;
    private const float CellSize = 4;

    private readonly Layer _ground = new();
    private readonly Layer _air = new();

    public void Clear()
    {
        _ground.Clear();
        _air.Clear();
    }

    public void Add(CrowdActor actor, int index)
    {
        var layer = actor.Has(BodyFlags.Airborne) ? _air : _ground;
        layer.Add(actor, index);
    }

    public void Sort()
    {
        _ground.Entries.Sort();
        _air.Entries.Sort();
    }

    public static bool SamplesContacts(long tag, long tick) =>
        (tick + tag) % ContactTicks == 0 || tick % SteerTicks == tag % SteerTicks;

    public void Find(CrowdActor actor, double reachScale, long tick)
    {
        actor.Neighbors.Clear();
        if (actor.Has(BodyFlags.Burrowed) && !actor.Has(BodyFlags.BurrowMobile))
            return;

        var layer = actor.Has(BodyFlags.Airborne) ? _air : _ground;
        float reach = (float)((actor.Radius + layer.MaxRadius) * reachScale + 0.5);
        int firstX = Cell(actor.Position.X - reach), lastX = Cell(actor.Position.X + reach);
        int firstY = Cell(actor.Position.Y - reach), lastY = Cell(actor.Position.Y + reach);
        bool contactsOnly = reachScale == ContactScale;

        for (int x = firstX; x <= lastX; x++)
        {
            for (int index = layer.LowerBound(x, firstY); index < layer.Entries.Count; index++)
            {
                var entry = layer.Entries[index];
                if (entry.X != x || entry.Y > lastY)
                    break;

                var other = entry.Actor;
                if (other == actor || other.Has(BodyFlags.Walkable))
                    continue;
                if (contactsOnly && other.Tag < actor.Tag &&
                    (actor.Has(BodyFlags.Marching) || !other.Has(BodyFlags.Marching) || SamplesContacts(other.Tag, tick)))
                    continue;

                double bound = (actor.Radius + other.Radius) * reachScale + 0.5;
                if (actor.Position.DistanceSquaredTo(other.Position) > bound * bound)
                    continue;
                if (actor.Has(BodyFlags.Burrowed)
                    ? !other.Has(BodyFlags.Structure) && !other.Has(BodyFlags.BurrowMobile)
                    : other.Has(BodyFlags.Burrowed))
                    continue;
                if (!other.Has(BodyFlags.Structure) &&
                    (actor.Has(BodyFlags.MineralWalker) || other.Has(BodyFlags.MineralWalker)))
                    continue;

                actor.Neighbors.Add(other);
            }
        }
    }

    private static int Cell(float coordinate) => (int)MathF.Floor(coordinate / CellSize);

    // Cell membership is fixed at tick start. Each entry reads the actor's
    // live position as the passes move it, in the original insertion order.
    private readonly record struct Entry(int X, int Y, int Index, CrowdActor Actor) : IComparable<Entry>
    {
        public int CompareTo(Entry other)
        {
            int result = X.CompareTo(other.X);
            if (result != 0)
                return result;
            result = Y.CompareTo(other.Y);
            return result != 0 ? result : Index.CompareTo(other.Index);
        }
    }

    private sealed class Layer
    {
        public readonly List<Entry> Entries = new();
        public double MaxRadius;

        public void Clear()
        {
            Entries.Clear();
            MaxRadius = 0;
        }

        public void Add(CrowdActor actor, int index)
        {
            Entries.Add(new Entry(Cell(actor.Position.X), Cell(actor.Position.Y), index, actor));
            MaxRadius = Math.Max(MaxRadius, actor.Radius);
        }

        public int LowerBound(int x, int y)
        {
            int first = 0, last = Entries.Count;
            while (first < last)
            {
                int middle = first + (last - first) / 2;
                var entry = Entries[middle];
                if (entry.X < x || (entry.X == x && entry.Y < y))
                    first = middle + 1;
                else
                    last = middle;
            }
            return first;
        }
    }
}
