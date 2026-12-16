// The last 10 minutes of every graphed reading, kept in memory only. The widget owns one instance and
// hands it to the panel view (which shows the live values of the same sensors) and the popup (which draws it).

import QtQuick
import org.kde.ksysguard.sensors as Sensors

Item {
    id: root

    readonly property int spanMs: 10 * 60000
    readonly property int stepMs: 2000

    property var samples: []   // oldest first: { t, cpu, ram, temp, down, up }; null where unread
    property double now: Date.now()
    property int revision: 0   // goes up with every sample; samples itself is changed in place

    // The sensors themselves, so the panel view reads these and doesn't open a second set.
    readonly property var cpu: cpuSensor
    readonly property var ram: ramSensor
    readonly property var temp: tempSensor
    readonly property var down: downSensor
    readonly property var up: upSensor

    readonly property real ramTotal: ramTotalSensor.value ?? 0
    readonly property var units: ({ cpu: cpu.unit, ram: ram.unit, temp: temp.unit, down: down.unit, up: up.unit })

    function read(sensor) { return typeof sensor.value === "number" && isFinite(sensor.value) ? sensor.value : null }
    function record() {
        now = Date.now()
        samples.push({ t: now, cpu: read(cpu), ram: read(ram), temp: read(temp), down: read(down), up: read(up) })
        while (samples.length && samples[0].t < now - spanMs) samples.shift()
        revision++
    }

    Sensors.Sensor { id: cpuSensor; sensorId: "cpu/all/usage"; updateRateLimit: 1000 }
    Sensors.Sensor { id: ramSensor; sensorId: "memory/physical/used"; updateRateLimit: 1000 }
    Sensors.Sensor { id: ramTotalSensor; sensorId: "memory/physical/total"; updateRateLimit: 1000 }
    Sensors.Sensor { id: tempSensor; sensorId: "cpu/all/averageTemperature"; updateRateLimit: 1000 }
    Sensors.Sensor { id: downSensor; sensorId: "network/all/download"; updateRateLimit: 1000 }
    Sensors.Sensor { id: upSensor; sensorId: "network/all/upload"; updateRateLimit: 1000 }

    Timer { interval: root.stepMs; running: true; repeat: true; onTriggered: root.record() }
}
