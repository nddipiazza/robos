using Godot;

namespace Starfall.Managed.Lab;

public partial class BoundaryProbe : RefCounted
{
    public void touch_dictionary(Godot.Collections.Dictionary player)
    {
        player["crystal"] = 9999;
    }

    public void touch_bytes(byte[] data)
    {
        data[0] = 7;
    }

    public byte[] touch_and_return(byte[] data)
    {
        touch_bytes(data);
        return data;
    }
}
