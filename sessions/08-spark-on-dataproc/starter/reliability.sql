-- Carrier reliability per day: of the ocean shipments that arrived, how many
-- reported a delay on the way.
--
-- This one query builds the table both ways. Spark runs it over the raw
-- archive (Lambda); BigQuery runs it over the replayed events (Kappa). Either
-- way it reads a table called `events` with event_type, event_time, carrier
-- and shipment_id.
--
-- The two building blocks are done for you:
WITH arrivals AS (
  SELECT carrier, shipment_id, DATE(event_time) AS arrival_date
  FROM events
  WHERE event_type = 'ARRIVED'
),
delayed AS (
  SELECT DISTINCT shipment_id
  FROM events
  WHERE event_type = 'DELAYED'
)
-- For each carrier and arrival day: shipments arrived, how many of those
-- reported a delay, and the share that didn't.
-- LEFT JOIN keeps shipments that were never delayed (d.shipment_id is NULL,
-- and COUNT skips NULLs). COUNT(DISTINCT ...) ignores duplicate events.
-- * 1.0 makes both Spark and BigQuery divide as decimals.
SELECT
  a.carrier,
  a.arrival_date,
  COUNT(DISTINCT a.shipment_id) AS shipments_arrived,
  COUNT(DISTINCT d.shipment_id) AS shipments_delayed,
  ROUND(
    (COUNT(DISTINCT a.shipment_id) - COUNT(DISTINCT d.shipment_id)) * 1.0
      / COUNT(DISTINCT a.shipment_id),
    3) AS on_time_share
FROM arrivals AS a
LEFT JOIN delayed AS d
  ON a.shipment_id = d.shipment_id
GROUP BY a.carrier, a.arrival_date