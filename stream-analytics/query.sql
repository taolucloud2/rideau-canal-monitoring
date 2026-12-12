-- Rideau Canal Skateway - Stream Analytics Query
-- Aggregates raw sensor readings into 5-minute tumbling windows
-- per location, adds a safety status, and sends the results to
-- Cosmos DB (for the dashboard) and Blob Storage (for archiving).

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
        -- Document id required by the assignment: {location}-{timestamp}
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
        -- Safety rules from the assignment
        CASE
            WHEN avgIceThickness >= 30 AND avgSurfaceTemperature <= -2 THEN 'Safe'
            WHEN avgIceThickness >= 25 AND avgSurfaceTemperature <= 0 THEN 'Caution'
            ELSE 'Unsafe'
        END AS safetyStatus
    FROM Aggregated
)

-- Hot path: latest aggregations for the dashboard
SELECT * INTO [cosmos-output] FROM Results

-- Cold path: archive every aggregation as line-separated JSON
SELECT * INTO [blob-output] FROM Results