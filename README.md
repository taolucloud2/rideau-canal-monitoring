# Rideau Canal Skateway Monitoring

Real-time monitoring system for the Rideau Canal Skateway. Simulated sensors send ice and weather data to Azure IoT Hub, Stream Analytics aggregates it every 5 minutes, and the results are shown on a live web dashboard.

## 1. Student Information

- **Name:** Tao Lu
- **Student ID:** 41284860
- **Course:** CST8916 – Fall 2026

| Repository                                                                                      | Description               |
| ----------------------------------------------------------------------------------------------- | ------------------------- |
| [rideau-canal-monitoring](https://github.com/taolucloud2/rideau-canal-monitoring)               | Documentation (this repo) |
| [rideau-canal-sensor-simulation](https://github.com/taolucloud2/rideau-canal-sensor-simulation) | IoT sensor simulator      |
| [rideau-canal-dashboard](https://github.com/taolucloud2/rideau-canal-dashboard)                 | Web dashboard             |

## 2. Scenario

**Problem:** Ice conditions on the skateway change quickly. The NCC needs real-time data to decide if it is safe for skaters.

**Objectives:**

- Monitor 3 locations: Dow's Lake, Fifth Avenue, NAC
- Aggregate data every 5 minutes
- Classify each location as Safe, Caution or Unsafe
- Show live data on a web dashboard and archive history

## 3. Architecture

![Architecture](architecture/architecture-diagram.png)

**Data flow:**

1. Python simulator sends one JSON reading per location every 10 seconds to IoT Hub
2. Stream Analytics aggregates readings into 5-minute tumbling windows
3. Results go to Cosmos DB (for the dashboard) and Blob Storage (archive)
4. Dashboard reads Cosmos DB and refreshes every 30 seconds

**Azure services:**

| Service               | Purpose                      |
| --------------------- | ---------------------------- |
| IoT Hub (Free tier)   | Receive sensor data          |
| Stream Analytics      | Real-time processing         |
| Cosmos DB (Free tier) | Store data for the dashboard |
| Blob Storage          | Archive historical data      |
| App Service           | Host the dashboard           |

## 4. Implementation

## 5. Repository Links

- Sensor simulation: https://github.com/taolucloud2/rideau-canal-sensor-simulation
- Web dashboard: https://github.com/taolucloud2/rideau-canal-dashboard
- Live dashboard: [TODO: App Service URL]

## 6. Video Demonstration

## 7. Setup Instructions

**Prerequisites:** Azure subscription, Python 3.10+, Node.js 18+, Git

**Steps:**

1. Create IoT Hub and register 3 devices
2. Create Cosmos DB (database `RideauCanalDB`, container `SensorAggregations`, partition key `/location`)
3. Create Storage account with container `historical-data`
4. Create Stream Analytics job, add input/outputs, paste the query, start the job
5. Run the simulator – see [simulator README](https://github.com/taolucloud2/rideau-canal-sensor-simulation)
6. Run or deploy the dashboard – see [dashboard README](https://github.com/taolucloud2/rideau-canal-dashboard)

## 8. Results and Analysis

## 9. Challenges and Solutions

## 10. AI Tools Disclosure (if used)

## 11. References
