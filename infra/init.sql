-- Initialize Postgres schema for EuroGrid-Sync

CREATE TABLE IF NOT EXISTS watchlisted_countries (
  country_code TEXT PRIMARY KEY,
  country_name TEXT NOT NULL,
  min_carbon_intensity NUMERIC DEFAULT 0,
  max_carbon_intensity NUMERIC
);

INSERT INTO watchlisted_countries (country_code, country_name, min_carbon_intensity, max_carbon_intensity)
VALUES
  ('DE', 'Germany', 0, 250),
  ('FR', 'France', 0, 150),
  ('ES', 'Spain', 0, 150)
ON CONFLICT (country_code) DO NOTHING;
