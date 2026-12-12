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

1. A Python simulator runs on my local machine and sends one JSON reading per location every 10 seconds to IoT Hub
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
| App Service (Free F1) | Host the dashboard           |

## 4. Implementation Overview

### 4.1 IoT Sensor Simulation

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

### 4.2 Azure IoT Hub Configuration

| Setting        | Value                                     |
| -------------- | ----------------------------------------- |
| Name           | `iothub-rideau-taolu`                     |
| Tier           | Free (8,000 messages/day)                 |
| Region         | Canada Central                            |
| Devices        | `dows-lake`, `fifth-avenue`, `nac`        |
| Authentication | Symmetric key (device connection strings) |

### 4.3 Stream Analytics Job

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

### 4.4 Cosmos DB Setup

| Setting       | Value                                            |
| ------------- | ------------------------------------------------ |
| Account       | `cosmos-rideau-taolu` (API for NoSQL, free tier) |
| Database      | `RideauCanalDB`                                  |
| Container     | `SensorAggregations`                             |
| Partition key | `/location`                                      |
| Document id   | `{location}-{timestamp}`                         |
| Throughput    | 400 RU/s (manual)                                |

Partitioning by location means the dashboard's "latest reading per location" queries stay inside one partition, which makes them faster.

### 4.5 Blob Storage Configuration

| Setting         | Value                                                       |
| --------------- | ----------------------------------------------------------- |
| Storage account | `strideaucanaltaolu` (Standard LRS)                         |
| Container       | `historical-data`                                           |
| Path pattern    | `aggregations/{date}/{time}` (date `YYYY/MM/DD`, time `HH`) |
| Format          | JSON, line separated                                        |
| Write mode      | Append as results arrive                                    |

### 4.6 Web Dashboard

**Repository:** [rideau-canal-dashboard](https://github.com/taolucloud2/rideau-canal-dashboard)

- **Backend:** Node.js + Express. Reads Cosmos DB with `@azure/cosmos` and provides 4 REST endpoints: `/api/health`, `/api/latest`, `/api/history`, `/api/status`.
- **Frontend:** HTML, CSS and JavaScript with Chart.js, served by the same Express server.
- **Features:** location cards with safety badges, overall status, trend charts for the last hour, auto-refresh every 30 seconds.
- **Stale data handling:** if a location sends no data for more than 10 minutes, its status changes to **Unknown**, the overall status becomes Unknown, and a warning banner appears. An old "Safe" status is never shown as current.

### 4.7 Azure App Service Deployment

| Setting      | Value                                 |
| ------------ | ------------------------------------- |
| Web App      | `app-rideau-taolu`                    |
| Runtime      | Node 24 LTS, Linux                    |
| Region       | Canada Central                        |
| Pricing plan | Free F1                               |
| Deployment   | Deployment Center with GitHub Actions |
| App settings | `COSMOS_ENDPOINT`, `COSMOS_KEY`       |

- Every push to `main` in the dashboard repository builds and deploys the app automatically.
- Cosmos DB credentials are stored in App Settings, not in the code.
- The app listens on `process.env.PORT`, which App Service sets automatically.
- Live URL: https://app-rideau-taolu-g8eecmcddhgtf3fa.canadacentral-01.azurewebsites.net

Detailed deployment steps are in the [dashboard README](https://github.com/taolucloud2/rideau-canal-dashboard#6-deployment-to-azure-app-service).

## 5. Repository Links

- Sensor simulation: https://github.com/taolucloud2/rideau-canal-sensor-simulation
- Web dashboard: https://github.com/taolucloud2/rideau-canal-dashboard
- Live dashboard: https://app-rideau-taolu-g8eecmcddhgtf3fa.canadacentral-01.azurewebsites.net

## 6. Video Demonstration

[Watch the demo on YouTube](https://youtu.be/kwyZO-S6wAs)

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

### Sample Output

One 5-minute window from Cosmos DB, ending at 8:05 PM on Dec 10, 2026 (Ottawa time):

| Location     | Avg Ice (cm) | Avg Surface (°C) | Max Snow (cm) | Readings | Status  |
| ------------ | ------------ | ---------------- | ------------- | -------- | ------- |
| Dow's Lake   | 32.61        | -5.70            | 3.2           | 29       | Safe    |
| Fifth Avenue | 27.73        | -1.87            | 7.5           | 29       | Caution |
| NAC          | 23.66        | 0.38             | 10.4          | 29       | Unsafe  |

![Cosmos DB sample documents](screenshots/05-cosmos-db-data.png)

All other screenshots are in the [`screenshots/`](screenshots/) folder.

### Data Analysis

- **Dow's Lake** is **Safe**: ice 32.61 cm (≥ 30) and surface -5.70 °C (≤ -2).
- **Fifth Avenue** is **Caution**: ice 27.73 cm is not enough for Safe, but it is ≥ 25 cm and the surface is below 0 °C.
- **NAC** is **Unsafe**: ice 23.66 cm is less than 25 cm.
- The 5-minute average makes the status stable. NAC's surface temperature changed from -0.4 to 1.5 °C in this window, but the average (0.38 °C) gives one clear result.

### System Performance

- Each window had about **30 readings per location** (one every 10 seconds).
- New results appeared in Cosmos DB about **1–2 minutes** after each window ended.
- On the Free App Service plan, the first page load after a break takes about 20–30 seconds.

## 9. Challenges and Solutions

**Challenge:** After I deployed the dashboard to App Service, I noticed a problem. When the Stream Analytics job was stopped, no new data arrived, but the dashboard still showed the old data and the old safety status. For example, a location could still show "Safe" even though there was no recent data. This could mislead staff into thinking the ice was safe.

**Solution:** I added a freshness check. If the newest data for a location is more than 10 minutes old, the dashboard shows **Unknown** instead of the old status. The overall status also becomes Unknown, the data feed shows **Stale**, and a warning banner lists the locations with no recent data. The old readings are still shown but faded, so staff can see the last values without trusting them as current.

## 10. AI Tools Disclosure

I used Claude (Anthropic) to help with coding and writing the README files; I set up the Azure resources, tested the system, and reviewed and understood all the code myself.

## 11. References

- [Azure Cosmos DB for NoSQL](https://learn.microsoft.com/azure/cosmos-db/nosql/)
- [Azure App Service](https://learn.microsoft.com/azure/app-service/)
- [Chart.js](https://www.chartjs.org/)
