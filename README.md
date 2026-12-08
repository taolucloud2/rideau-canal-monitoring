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

## 5. Implementation Overview

### 5.1 IoT Sensor Simulation

**Repository:** [rideau-canal-sensor-simulation](https://github.com/taolucloud2/rideau-canal-sensor-simulation)

- Python script using the `azure-iot-device` SDK.
- Simulates 3 devices (`dows-lake`, `fifth-avenue`, `nac`), each connecting with its own connection string from a `.env` file.
- Sends one JSON reading per location every **10 seconds**.
- Each value changes by a small random amount and is pulled back toward a typical level for its location, so the data looks like a real sensor. The typical levels differ so the dashboard shows Safe, Caution and Unsafe.

Example message:

```json
{
  "location": "dows-lake",
  "timestamp": "2026-12-08T19:52:16.381951+00:00",
  "iceThickness": 33.9,
  "surfaceTemperature": -4.4,
  "snowAccumulation": 3.2,
  "externalTemperature": -9.3
}
```

### 5.2 Azure IoT Hub Configuration

| Setting        | Value                                     |
| -------------- | ----------------------------------------- |
| Name           | `iothub-rideau-taolu`                     |
| Tier           | Free (8,000 messages/day)                 |
| Region         | Canada Central                            |
| Devices        | `dows-lake`, `fifth-avenue`, `nac`        |
| Authentication | Symmetric key (device connection strings) |

### 5.3 Stream Analytics Job

| Setting | Value                                                     |
| ------- | --------------------------------------------------------- |
| Name    | `asa-rideau-taolu`                                        |
| Input   | `iothub-input` – IoT Hub, JSON, UTF-8                     |
| Outputs | `cosmos-output` (Cosmos DB), `blob-output` (Blob Storage) |
| Window  | 5-minute tumbling window, grouped by location             |

The query (also in [`stream-analytics/query.sql`](stream-analytics/query.sql)):

```sql
WITH Aggregated AS (
    SELECT
        location,
        System.Timestamp() AS windowEnd,
        AVG(iceThickness) AS avgIceThickness,
        MIN(iceThickness) AS minIceThickness,
        MAX(iceThickness) AS maxIceThickness,
        AVG(surfaceTemperature) AS avgSurfaceTemperature,
        MIN(surfaceTemperature) AS minSurfaceTemperature,
        MAX(surfaceTemperature) AS maxSurfaceTemperature,
        MAX(snowAccumulation) AS maxSnowAccumulation,
        AVG(externalTemperature) AS avgExternalTemperature,
        COUNT(*) AS readingCount
    FROM [iothub-input] TIMESTAMP BY [timestamp]
    GROUP BY location, TumblingWindow(minute, 5)
),
Results AS (
    SELECT
        CONCAT(location, '-', CAST(windowEnd AS nvarchar(max))) AS id,
        location,
        windowEnd,
        ROUND(avgIceThickness, 2) AS avgIceThickness,
        minIceThickness,
        maxIceThickness,
        ROUND(avgSurfaceTemperature, 2) AS avgSurfaceTemperature,
        minSurfaceTemperature,
        maxSurfaceTemperature,
        maxSnowAccumulation,
        ROUND(avgExternalTemperature, 2) AS avgExternalTemperature,
        readingCount,
        CASE
            WHEN avgIceThickness >= 30 AND avgSurfaceTemperature <= -2 THEN 'Safe'
            WHEN avgIceThickness >= 25 AND avgSurfaceTemperature <= 0 THEN 'Caution'
            ELSE 'Unsafe'
        END AS safetyStatus
    FROM Aggregated
)
SELECT * INTO [cosmos-output] FROM Results
SELECT * INTO [blob-output] FROM Results
```

Key points:

- `TIMESTAMP BY [timestamp]` uses the time the reading was taken, not the time it arrived.
- `CONCAT(location, '-', windowEnd)` creates the document id required by Cosmos DB.
- The `CASE` statement applies the safety rules.

### 5.4 Cosmos DB Setup

| Setting       | Value                                            |
| ------------- | ------------------------------------------------ |
| Account       | `cosmos-rideau-taolu` (API for NoSQL, free tier) |
| Database      | `RideauCanalDB`                                  |
| Container     | `SensorAggregations`                             |
| Partition key | `/location`                                      |
| Document id   | `{location}-{timestamp}`                         |
| Throughput    | 400 RU/s (manual)                                |

Partitioning by location means the dashboard's "latest reading per location" queries stay inside one partition, which is faster and uses fewer RUs.

### 5.5 Blob Storage Configuration

| Setting         | Value                                                       |
| --------------- | ----------------------------------------------------------- |
| Storage account | `strideaucanaltaolu` (Standard LRS)                         |
| Container       | `historical-data`                                           |
| Path pattern    | `aggregations/{date}/{time}` (date `YYYY/MM/DD`, time `HH`) |
| Format          | JSON, line separated                                        |
| Write mode      | Append as results arrive                                    |

### 5.6 Web Dashboard

**Repository:** [rideau-canal-dashboard](https://github.com/taolucloud2/rideau-canal-dashboard)

- **Backend:** Node.js + Express. Reads Cosmos DB with `@azure/cosmos` and provides 4 REST endpoints: `/api/health`, `/api/latest`, `/api/history`, `/api/status`.
- **Frontend:** HTML, CSS and JavaScript with Chart.js, served by the same Express server.
- **Features:** location cards with safety badges, overall status, trend charts for the last hour, auto-refresh every 30 seconds.
- **Stale data handling:** if a location sends no data for more than 10 minutes, its status changes to **Unknown**, the overall status becomes Unknown, and a warning banner appears. An old "Safe" status is never shown as current.

### 5.7 Azure App Service Deployment

| Setting      | Value                                         |
| ------------ | --------------------------------------------- |
| Web App      | `app-rideau-taolu`                            |
| Runtime      | Node.js, Linux                                |
| Region       | Canada Central                                |
| Deployment   | [TODO: GitHub Deployment Center / zip deploy] |
| App settings | `COSMOS_ENDPOINT`, `COSMOS_KEY`               |

- Cosmos DB credentials are stored in App Settings, not in the code.
- The app listens on `process.env.PORT`, which App Service sets automatically.
- Live URL: [TODO: App Service URL]

Detailed deployment steps are in the [dashboard README](https://github.com/taolucloud2/rideau-canal-dashboard#6-deployment-to-azure-app-service).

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
