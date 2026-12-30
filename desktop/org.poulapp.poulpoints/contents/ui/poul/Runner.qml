import QtQuick
import org.kde.plasma.plasma5support as P5Support

// Runs a command and gives back what it wrote.
P5Support.DataSource {
    id: runner
    signal finished(string command, string output, int code)
    engine: "executable"
    connectedSources: []
    onNewData: (source, data) => {
        disconnectSource(source);
        finished(source, data["stdout"] || "", data["exit code"] ?? 0);
    }
    function run(command) { connectSource(command); }
}
