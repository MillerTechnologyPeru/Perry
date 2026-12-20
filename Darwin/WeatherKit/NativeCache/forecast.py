#!/usr/bin/env python3
"""Fetch Open-Meteo data for the native WeatherDaemon cache writer."""

import argparse
from collections import Counter
from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
from statistics import mean
from urllib.parse import urlencode
from urllib.request import urlopen, Request
from zoneinfo import ZoneInfo


HOURLY = (
    "temperature_2m,apparent_temperature,relative_humidity_2m,dew_point_2m,"
    "precipitation_probability,precipitation,rain,snowfall,weather_code,pressure_msl,"
    "cloud_cover,cloud_cover_low,cloud_cover_mid,cloud_cover_high,visibility,"
    "wind_speed_10m,wind_direction_10m,wind_gusts_10m,uv_index,is_day"
)
CURRENT = HOURLY.replace("precipitation_probability,", "")
DAILY = (
    "weather_code,temperature_2m_max,temperature_2m_min,sunrise,sunset,uv_index_max,"
    "precipitation_sum,rain_sum,snowfall_sum,precipitation_probability_max,"
    "wind_speed_10m_max,wind_gusts_10m_max,wind_direction_10m_dominant"
)
PRODUCTS = (
    "airQuality,currentWeather,dataNotice,forecastDaily,forecastHourly,forecastNextHour,"
    "locationInfo,news,historicalComparisons,weatherAlerts,weatherChanges"
)
CONDITIONS = {
    0: "Clear", 1: "MostlyClear", 2: "PartlyCloudy", 3: "Cloudy",
    45: "Foggy", 48: "Foggy", 51: "Drizzle", 53: "Drizzle", 55: "Drizzle",
    56: "FreezingDrizzle", 57: "FreezingDrizzle", 61: "Rain", 63: "Rain",
    65: "HeavyRain", 66: "FreezingRain", 67: "FreezingRain", 71: "Snow",
    73: "Snow", 75: "HeavySnow", 77: "Flurries", 80: "Rain", 81: "Rain",
    82: "HeavyRain", 85: "Snow", 86: "HeavySnow", 95: "Thunderstorms",
    96: "Thunderstorms", 99: "Thunderstorms",
}


def timestamp(value):
    return datetime.fromtimestamp(value, timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def records(columns):
    return [dict(zip(columns, values)) for values in zip(*columns.values(), strict=True)]


def total(rows, key):
    return sum(row[key] for row in rows)


def precipitation_type(rows):
    rain, snow = total(rows, "rain"), total(rows, "snowfall")
    if rain and snow:
        return "Mixed"
    if snow:
        return "Snow"
    if rain:
        return "Rain"
    return "Clear"


def precipitation_breakdown(rows):
    amounts = []
    for key, kind in [("rain", "Rain"), ("snowfall", "Snow")]:
        value = total(rows, key)
        if value > 0:
            snow = value if kind == "Snow" else 0.0
            amounts.append({
                "precipitationType": kind, "expected": value,
                "minimumSnow": snow, "maximumSnow": snow, "expectedSnow": snow,
            })
    return amounts


def atmospheric(row):
    return {
        "cloudCover": row["cloud_cover"] / 100,
        "cloudCoverLowAltPct": row["cloud_cover_low"] / 100,
        "cloudCoverMidAltPct": row["cloud_cover_mid"] / 100,
        "cloudCoverHighAltPct": row["cloud_cover_high"] / 100,
        "conditionCode": CONDITIONS[row["weather_code"]],
        "daylight": bool(row["is_day"]),
        "humidity": row["relative_humidity_2m"] / 100,
        "pressure": row["pressure_msl"],
        "temperature": row["temperature_2m"],
        "temperatureApparent": row["apparent_temperature"],
        "temperatureDewPoint": row["dew_point_2m"],
        "uvIndex": round(row["uv_index"]),
        "visibility": row["visibility"],
        "windDirection": row["wind_direction_10m"],
        "windGust": row["wind_gusts_10m"],
        "windSpeed": row["wind_speed_10m"],
    }


def hour(row):
    return {
        **atmospheric(row),
        "forecastStart": timestamp(row["time"]),
        "precipitationAmount": row["precipitation"],
        "precipitationChance": row["precipitation_probability"] / 100,
        "precipitationType": precipitation_type([row]),
        "perceivedPrecipitationIntensity": row["precipitation"],
        "snowfallIntensity": row["snowfall"],
    }


def day_part(rows, start, end, daylight):
    def values(key):
        return [row[key] for row in rows]

    return {
        "forecastStart": timestamp(start), "forecastEnd": timestamp(end),
        "conditionCode": CONDITIONS[Counter(values("weather_code")).most_common(1)[0][0]],
        "cloudCover": mean(values("cloud_cover")) / 100,
        "cloudCoverLowAltPct": mean(values("cloud_cover_low")) / 100,
        "cloudCoverMidAltPct": mean(values("cloud_cover_mid")) / 100,
        "cloudCoverHighAltPct": mean(values("cloud_cover_high")) / 100,
        "humidity": mean(values("relative_humidity_2m")) / 100,
        "humidityMax": max(values("relative_humidity_2m")) / 100,
        "humidityMin": min(values("relative_humidity_2m")) / 100,
        "temperatureMax": max(values("temperature_2m")),
        "temperatureMin": min(values("temperature_2m")),
        "temperatureApparentMax": max(values("apparent_temperature")),
        "temperatureApparentMin": min(values("apparent_temperature")),
        "precipitationAmount": total(rows, "precipitation"),
        "precipitationAmountByType": precipitation_breakdown(rows),
        "precipitationChance": max(values("precipitation_probability")) / 100,
        "precipitationType": precipitation_type(rows),
        "precipitationIntensityMax": max(values("precipitation")),
        "perceivedPrecipitationIntensityMax": max(values("precipitation")),
        "snowfallAmount": total(rows, "snowfall"),
        "visibilityMax": max(values("visibility")),
        "visibilityMin": min(values("visibility")),
        "windGustSpeedMax": max(values("wind_gusts_10m")),
        "windSpeed": mean(values("wind_speed_10m")),
        "windSpeedMax": max(values("wind_speed_10m")),
        "uvIndexMin": min(values("uv_index")), "uvIndexMax": max(values("uv_index")),
        "daylight": daylight,
    }


def convert(response, args, fetched_at):
    current = response["current"]
    hourly = records(response["hourly"])
    daily = records(response["daily"])
    local_zone = ZoneInfo(response["timezone"])
    now = current["time"]
    today = datetime.fromtimestamp(now, local_zone).date()

    def hours_between(start, end):
        return [row for row in hourly if start <= row["time"] < end]

    metadata = {
        "readTime": timestamp(fetched_at), "expireTime": timestamp(fetched_at + 900),
        "reportedTime": timestamp(now), "latitude": args.latitude, "longitude": args.longitude,
        "providerName": "Open-Meteo", "attributionUrl": "https://open-meteo.com/",
    }
    live = {
        **atmospheric(current), "metadata": metadata, "asOf": timestamp(now),
        "precipitationIntensity": current["precipitation"] * 3600 / current["interval"],
    }
    for count in (1, 6, 24):
        groups = {
            "Previous": hours_between(now - count * 3600, now),
            "Next": hours_between(now, now + count * 3600),
        }
        for direction, rows in groups.items():
            suffix = f"{count}h" if direction == "Previous" else f"Next{count}h"
            live[f"precipitationAmount{suffix}"] = total(rows, "precipitation")
            live[f"snowfallAmount{suffix}"] = total(rows, "snowfall")
            live[f"precipitationAmount{direction}{count}hByType"] = precipitation_breakdown(rows)

    days = []
    for row, following in zip(daily, daily[1:]):
        start, end = row["time"], following["time"]
        date = datetime.fromtimestamp(start, local_zone).date()
        if date < today - timedelta(days=1):
            continue
        rows = hours_between(start, end)
        sunrise, sunset, tomorrow_sunrise = row["sunrise"], row["sunset"], following["sunrise"]
        if any(value is None for value in (sunrise, sunset, tomorrow_sunrise)):
            continue
        day_rows = hours_between(sunrise, sunset)
        night_rows = hours_between(sunset, tomorrow_sunrise)
        if not day_rows or not night_rows:
            continue
        warmest = max(rows, key=lambda value: value["temperature_2m"])
        coldest = min(rows, key=lambda value: value["temperature_2m"])
        day = {
            "forecastStart": timestamp(start), "conditionCode": CONDITIONS[row["weather_code"]],
            "humidityMax": max(value["relative_humidity_2m"] for value in rows) / 100,
            "humidityMin": min(value["relative_humidity_2m"] for value in rows) / 100,
            "maxUvIndex": round(row["uv_index_max"]), "precipitationAmount": row["precipitation_sum"],
            "precipitationAmountByType": precipitation_breakdown(rows),
            "precipitationChance": row["precipitation_probability_max"] / 100,
            "precipitationType": precipitation_type(rows), "snowfallAmount": row["snowfall_sum"],
            "sunrise": timestamp(sunrise), "sunset": timestamp(sunset),
            "temperatureMax": row["temperature_2m_max"], "temperatureMaxTime": timestamp(warmest["time"]),
            "temperatureMin": row["temperature_2m_min"], "temperatureMinTime": timestamp(coldest["time"]),
            "visibilityMax": max(value["visibility"] for value in rows),
            "visibilityMin": min(value["visibility"] for value in rows),
            "windGustSpeedMax": row["wind_gusts_10m_max"],
            "windSpeedAvg": mean(value["wind_speed_10m"] for value in rows),
            "windSpeedMax": row["wind_speed_10m_max"],
            "daytimeForecast": day_part(day_rows, sunrise, sunset, True),
            "overnightForecast": day_part(night_rows, sunset, tomorrow_sunrise, False),
        }
        rest = hours_between(max(now, start), end)
        if date == today and rest:
            day["restOfDayForecast"] = day_part(rest, max(now, start), end, bool(current["is_day"]))
        days.append(day)

    return {
        "currentWeather": live,
        "forecastHourly": {"metadata": metadata, "hours": [hour(row) for row in hourly]},
        "forecastDaily": {"metadata": metadata, "days": days},
        "locationInfo": {
            "metadata": metadata, "primaryName": args.city, "secondaryName": args.region,
            "countryCode": args.country, "timeZone": response["timezone"],
        },
        # Open-Meteo does not supply news placements.
        "news": {"metadata": metadata, "placements": []},
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("latitude", type=float)
    parser.add_argument("longitude", type=float)
    parser.add_argument("city")
    parser.add_argument("region")
    parser.add_argument("country", help="Two-letter country code")
    parser.add_argument("output", type=Path)
    parser.add_argument("--language", default="en-001", help="Weather request language")
    args = parser.parse_args()
    if not -90 <= args.latitude <= 90 or not -180 <= args.longitude <= 180:
        parser.error("Invalid coordinate")
    if len(args.country) != 2 or not args.country.isalpha():
        parser.error("Invalid country code")
    args.country = args.country.upper()
    params = {
        "latitude": args.latitude, "longitude": args.longitude,
        "current": CURRENT, "hourly": HOURLY, "daily": DAILY,
        "timezone": "auto", "timeformat": "unixtime", "past_days": 2, "forecast_days": 13,
    }
    base = os.environ.get("PERRY_WEATHERKIT_OPEN_METEO_URL", "https://api.open-meteo.com/v1/forecast")
    with urlopen(Request(f"{base}?{urlencode(params)}", headers={"User-Agent": "Perry WeatherKit"}), timeout=30) as stream:
        response = json.load(stream)
    data = convert(response, args, datetime.now(timezone.utc).timestamp())
    args.output.write_text(json.dumps(data, allow_nan=False))
    query = urlencode({
        "dataSets": PRODUCTS, "deviceLanguages": args.language,
        "relativeDailyEnd": 10, "relativeDailyStart": -1, "timezone": response["timezone"],
    }, safe=",")
    print(f"http://127.0.0.1/api/v1/weather/{args.language}/{args.latitude}/{args.longitude}?{query}")


if __name__ == "__main__":
    main()
