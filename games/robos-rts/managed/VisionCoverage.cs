using System;
using System.Collections.Generic;
using Godot;
using PackedArrays = Godot.Collections.Array;

namespace Starfall.Managed;

// Vision.gd owns the saved fog cells and building memory. This kernel replaces
// only the deterministic stamping and row-prefix passes.
public partial class VisionCoverage : RefCounted
{
    private const int CellSize = 4;
    private const byte Explored = 1;
    private const byte Visible = 2;

    private readonly Dictionary<double, int[]> _disks = new();
    private int[] _ground = Array.Empty<int>();
    private int[] _high = Array.Empty<int>();
    private byte[] _rows = Array.Empty<byte>();

    public PackedArrays rasterize(int width, int height, int tick, byte[] highCells,
        int[] sources, double[] radii, byte[] cells, int[] lastSeen, byte[] previousRows)
    {
        int stride = width + 1;
        bool elevated = highCells.Length != 0;
        int rowBufferLength = stride * height;
        if (_ground.Length != rowBufferLength)
        {
            _ground = new int[rowBufferLength];
            _high = new int[rowBufferLength];
        }
        else
        {
            Array.Clear(_ground);
            if (elevated)
                Array.Clear(_high);
        }
        if (_rows.Length != height)
            _rows = new byte[height];
        else
            Array.Clear(_rows);

        for (int source = 0; source < radii.Length; source++)
        {
            int offset = source * 3;
            int centerX = sources[offset];
            int centerY = sources[offset + 1];
            bool seesHigh = sources[offset + 2] != 0;
            int[] disk = Disk(radii[source]);
            int top = centerY - disk.Length / 2;
            int end = Math.Min(height, top + disk.Length);
            for (int y = Math.Max(0, top); y < end; y++)
            {
                int reach = disk[y - top];
                int left = y * stride + Math.Max(0, centerX - reach);
                int right = y * stride + Math.Min(width, centerX + reach + 1);
                _rows[y] = 1;
                _ground[left]++;
                _ground[right]--;
                if (seesHigh)
                {
                    _high[left]++;
                    _high[right]--;
                }
            }
        }

        for (int y = 0; y < height; y++)
        {
            if (_rows[y] == 0 && previousRows[y] == 0)
                continue;
            previousRows[y] = _rows[y];
            int ground = 0;
            int high = 0;
            int row = y * stride;
            int firstCell = y * width;
            for (int x = 0; x < width; x++)
            {
                ground += _ground[row + x];
                int cell = firstCell + x;
                int coverage = ground;
                if (elevated)
                {
                    high += _high[row + x];
                    if (highCells[cell] != 0)
                        coverage = high;
                }
                if (coverage > 0)
                {
                    cells[cell] = Visible;
                    lastSeen[cell] = tick + 1;
                }
                else if (cells[cell] == Visible)
                    cells[cell] = Explored;
            }
        }

        return new PackedArrays { cells, lastSeen, previousRows };
    }

    private int[] Disk(double radius)
    {
        if (_disks.TryGetValue(radius, out var disk))
            return disk;

        double cells = radius / CellSize;
        int extent = (int)Math.Floor(cells);
        if (extent < 0)
            return Array.Empty<int>();

        disk = new int[2 * extent + 1];
        for (int y = -extent; y <= extent; y++)
            disk[y + extent] = (int)Math.Floor(Math.Sqrt(cells * cells - y * y));
        _disks[radius] = disk;
        return disk;
    }
}
