using System.Diagnostics;
using System.Text;
using Godot;

namespace Starfall.Managed.Lab;

// Reads SimEngine a few times a second and never writes to it.
public partial class MatchPanel : PanelContainer
{
    private const double RefreshSeconds = 0.25;

    private Node _engine = null!;
    private Label _text = null!;
    private double _sinceRefresh = RefreshSeconds;
    private double _lastReadMs;
    private bool _finished;

    public override void _Ready()
    {
        _engine = GetNode("/root/SimEngine");
        MouseFilter = MouseFilterEnum.Ignore;
        _text = new Label { MouseFilter = MouseFilterEnum.Ignore };
        AddChild(_text);
        Position = new Vector2(16, 96);
        _engine.Connect("match_finished", Callable.From(OnMatchFinished));
        _engine.Connect("scenario_loaded", Callable.From<string>(OnScenarioLoaded));
    }

    public override void _Process(double delta)
    {
        _sinceRefresh += delta;
        if (_sinceRefresh < RefreshSeconds)
            return;
        _sinceRefresh = 0;
        _text.Text = Describe();
    }

    private string Describe()
    {
        var clock = Stopwatch.StartNew();
        long tick = _engine.Get("tick").AsInt64();
        double seconds = _engine.Get("sim_time").AsDouble();
        var players = _engine.Get("players").AsGodotDictionary();
        var units = _engine.Get("units").AsGodotDictionary();

        var text = new StringBuilder();
        text.AppendLine($"Tick {tick}   {(int)seconds / 60}:{(int)seconds % 60:00}");
        foreach (var (id, value) in players)
        {
            var player = value.AsGodotDictionary();
            int owner = id.AsInt32();
            text.AppendLine($"P{owner}  crystal {player["crystal"]}  supply {player["supply_used"]}/{player["supply_cap"]}  army {CountArmy(units, owner)}");
        }
        text.Append($"read took {_lastReadMs:0.000} ms");
        if (_finished)
            text.Append("\nMatch over");
        _lastReadMs = clock.Elapsed.TotalMilliseconds;
        return text.ToString();
    }

    private static int CountArmy(Godot.Collections.Dictionary units, int owner)
    {
        int count = 0;
        foreach (var value in units.Values)
        {
            var unit = value.AsGodotDictionary();
            if (unit["owner"].AsInt32() == owner && !unit["is_structure"].AsBool() && !unit["is_worker"].AsBool())
                count++;
        }
        return count;
    }

    private void OnMatchFinished() => _finished = true;

    private void OnScenarioLoaded(string scenarioName) => _finished = false;
}
