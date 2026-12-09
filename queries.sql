-- Студент №10

-- Завдання 1
SELECT category, count(*) AS objects_count
FROM places
GROUP BY category
ORDER BY objects_count DESC, category;

SELECT kind, count(*) AS polygons_count
FROM areas
GROUP BY kind
ORDER BY kind;

-- Завдання 2
SELECT name,
       ST_Area(geom) AS area_geometry_degrees,
       ST_Area(geom::geography) AS area_geography_m2,
       ST_Area(ST_Transform(geom, 32636)) AS area_utm_m2,
       ST_Area(ST_Transform(geom, 32636)) / NULLIF(ST_Area(geom::geography), 0) AS utm_to_geography_ratio
FROM areas
WHERE kind = 'університет'
ORDER BY area_geography_m2 DESC;

-- Завдання 3. Радіус для варіанта 10 — 400 м
SELECT category, count(*) AS objects_count
FROM places
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 400)
GROUP BY category
ORDER BY objects_count DESC, category;

-- Завдання 4
SELECT a.name, a.kind, count(p.id) AS inside
FROM areas a
LEFT JOIN places p ON ST_Contains(a.geom, p.geom::geometry)
GROUP BY a.id, a.name, a.kind
ORDER BY inside DESC, a.name
LIMIT 5;

SELECT count(*) AS empty_areas
FROM areas a
WHERE NOT EXISTS (
    SELECT 1 FROM places p
    WHERE ST_Contains(a.geom, p.geom::geometry)
);

SELECT p.name, p.category
FROM areas a
JOIN places p ON ST_Contains(a.geom, p.geom::geometry)
WHERE a.name = 'Державний університет телекомунікацій'
ORDER BY p.category, p.name NULLS LAST;

-- Завдання 5. П'ять найближчих аптек
SELECT id, name, category,
       ST_Distance(geom, ST_GeogFromText('POINT(30.47708 50.42891)')) AS distance_m
FROM places
WHERE category = 'аптека'
ORDER BY geom <-> ST_GeogFromText('POINT(30.47708 50.42891)')
LIMIT 5;

-- Завдання 6
DROP TABLE IF EXISTS pings;
SELECT setseed(0.1);

CREATE TABLE pings AS
SELECT i AS id,
       ST_SetSRID(ST_MakePoint(30.455 + random() * 0.045, 50.415 + random() * 0.030), 4326)::geography AS geom
FROM generate_series(1, 200000) AS i;

ANALYZE pings;
SET jit = off;
SET max_parallel_workers_per_gather = 0;
\timing on

EXPLAIN ANALYZE
SELECT count(*) FROM pings
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 300);

CREATE INDEX pings_geom_idx ON pings USING gist (geom);
ANALYZE pings;

EXPLAIN ANALYZE
SELECT count(*) FROM pings
WHERE ST_DWithin(geom, ST_GeogFromText('POINT(30.47708 50.42891)'), 300);

-- Завдання 7. DBSCAN
WITH c AS (
    SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 50, minpoints := 5) OVER () AS cluster
    FROM places
    WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 50 AS eps_m, count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) s) AS biggest_cluster
FROM c;

WITH c AS (
    SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 100, minpoints := 5) OVER () AS cluster
    FROM places
    WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 100 AS eps_m, count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) s) AS biggest_cluster
FROM c;

WITH c AS (
    SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 200, minpoints := 5) OVER () AS cluster
    FROM places
    WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 200 AS eps_m, count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) s) AS biggest_cluster
FROM c;

-- Додаткове значення eps для порівняння: за потреби можна змінити 75
WITH c AS (
    SELECT ST_ClusterDBSCAN(ST_Transform(geom::geometry, 32636), eps := 75, minpoints := 5) OVER () AS cluster
    FROM places
    WHERE category IN ('кафе', 'ресторан', 'фастфуд', 'магазин')
)
SELECT 75 AS eps_m, count(DISTINCT cluster) AS clusters,
       count(*) FILTER (WHERE cluster IS NULL) AS noise,
       (SELECT max(n) FROM (SELECT count(*) AS n FROM c WHERE cluster IS NOT NULL GROUP BY cluster) s) AS biggest_cluster
FROM c;

-- Завдання 8. Монте-Карло: по три повтори для кожного розміру вибірки
WITH park AS (
    SELECT geom FROM areas WHERE name = 'Парк Супутник'
), box AS (
    SELECT ST_Envelope(geom) AS env FROM park
), sample_sizes(n) AS (
    VALUES (1000), (10000), (100000)
), samples AS (
    SELECT ss.n, r.rep,
           ST_SetSRID(ST_MakePoint(
               ST_XMin(b.env) + random() * (ST_XMax(b.env) - ST_XMin(b.env)),
               ST_YMin(b.env) + random() * (ST_YMax(b.env) - ST_YMin(b.env))
           ), 4326) AS p
    FROM box b
    CROSS JOIN sample_sizes ss
    CROSS JOIN generate_series(1, 3) r(rep)
    CROSS JOIN LATERAL generate_series(1, ss.n) i
)
SELECT s.n AS sample_points, s.rep AS repetition,
       round((count(*) FILTER (WHERE ST_Contains((SELECT geom FROM park), s.p))::numeric
              / count(*) * (SELECT ST_Area(env::geography) FROM box))::numeric) AS area_monte_carlo_m2,
       (SELECT round(ST_Area(geom::geography)) FROM park) AS area_exact_m2
FROM samples s
GROUP BY s.n, s.rep
ORDER BY s.n, s.rep;
