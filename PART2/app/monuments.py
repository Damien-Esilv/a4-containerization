from __future__ import annotations

import math
from typing import Any

PARIS_MONUMENTS: list[dict[str, Any]] = [
    {
        "id": "tour-eiffel",
        "name": "Eiffel Tower",
        "category": "monument",
        "lat": 48.8584,
        "lng": 2.2945,
        "description": "Champ-de-Mars, 7th arr.",
    },
    {
        "id": "trocadero",
        "name": "Trocadéro Esplanade",
        "category": "place",
        "lat": 48.8626,
        "lng": 2.2873,
        "description": "Panoramic view of the Eiffel Tower",
    },
    {
        "id": "arc-de-triomphe",
        "name": "Arc de Triomphe",
        "category": "monument",
        "lat": 48.8738,
        "lng": 2.2950,
        "description": "Place Charles-de-Gaulle",
    },
    {
        "id": "grand-palais",
        "name": "Grand Palais",
        "category": "monument",
        "lat": 48.8662,
        "lng": 2.3125,
        "description": "Avenue Winston-Churchill",
    },
    {
        "id": "pont-alexandre-iii",
        "name": "Pont Alexandre III",
        "category": "pont",
        "lat": 48.8639,
        "lng": 2.3135,
        "description": "Iconic ornate bridge over the Seine",
    },
    {
        "id": "invalides",
        "name": "Hôtel des Invalides",
        "category": "monument",
        "lat": 48.8566,
        "lng": 2.3126,
        "description": "Esplanade des Invalides, 7th arr.",
    },
    {
        "id": "concorde",
        "name": "Place de la Concorde",
        "category": "place",
        "lat": 48.8656,
        "lng": 2.3212,
        "description": "Luxor Obelisk",
    },
    {
        "id": "tuileries",
        "name": "Tuileries Garden",
        "category": "parc",
        "lat": 48.8635,
        "lng": 2.3275,
        "description": "Royal promenade between Concorde and Louvre",
    },
    {
        "id": "musee-orsay",
        "name": "Musée d'Orsay",
        "category": "monument",
        "lat": 48.8600,
        "lng": 2.3266,
        "description": "Quai Anatole-France, Left Bank",
    },
    {
        "id": "louvre",
        "name": "Louvre Pyramid",
        "category": "monument",
        "lat": 48.8606,
        "lng": 2.3376,
        "description": "Cour Napoléon, 1st arr.",
    },
    {
        "id": "palais-royal",
        "name": "Palais-Royal Garden",
        "category": "parc",
        "lat": 48.8648,
        "lng": 2.3379,
        "description": "Buren Columns and historic arcades",
    },
    {
        "id": "place-vendome",
        "name": "Place Vendôme",
        "category": "place",
        "lat": 48.8675,
        "lng": 2.3294,
        "description": "Vendôme Column, 1st arr.",
    },
    {
        "id": "opera-garnier",
        "name": "Opéra Garnier",
        "category": "monument",
        "lat": 48.8719,
        "lng": 2.3316,
        "description": "Palais Garnier, 9th arr.",
    },
    {
        "id": "pont-neuf",
        "name": "Pont Neuf",
        "category": "pont",
        "lat": 48.8571,
        "lng": 2.3413,
        "description": "Western tip of Île de la Cité",
    },
    {
        "id": "sainte-chapelle",
        "name": "Sainte-Chapelle",
        "category": "monument",
        "lat": 48.8554,
        "lng": 2.3450,
        "description": "Palais de la Cité",
    },
    {
        "id": "notre-dame",
        "name": "Notre-Dame Cathedral",
        "category": "monument",
        "lat": 48.8530,
        "lng": 2.3499,
        "description": "Île de la Cité, 4th arr.",
    },
    {
        "id": "luxembourg",
        "name": "Luxembourg Gardens",
        "category": "parc",
        "lat": 48.8462,
        "lng": 2.3372,
        "description": "Central pond and Senate Palace",
    },
    {
        "id": "pantheon",
        "name": "Panthéon",
        "category": "monument",
        "lat": 48.8462,
        "lng": 2.3464,
        "description": "Montagne Sainte-Geneviève, 5th arr.",
    },
    {
        "id": "place-des-vosges",
        "name": "Place des Vosges",
        "category": "place",
        "lat": 48.8556,
        "lng": 2.3655,
        "description": "Le Marais, 4th arr.",
    },
    {
        "id": "bastille",
        "name": "Place de la Bastille",
        "category": "place",
        "lat": 48.8532,
        "lng": 2.3692,
        "description": "July Column, 11th arr.",
    },
    {
        "id": "canal-saint-martin",
        "name": "Canal Saint-Martin",
        "category": "parc",
        "lat": 48.8717,
        "lng": 2.3655,
        "description": "Locks and footbridges, 10th arr.",
    },
    {
        "id": "sacre-coeur",
        "name": "Sacré-Cœur Basilica",
        "category": "monument",
        "lat": 48.8867,
        "lng": 2.3431,
        "description": "Montmartre hill, 18th arr.",
    },
    {
        "id": "moulin-rouge",
        "name": "Moulin Rouge",
        "category": "monument",
        "lat": 48.8841,
        "lng": 2.3322,
        "description": "Boulevard de Clichy, Pigalle",
    },
    {
        "id": "parc-monceau",
        "name": "Parc Monceau",
        "category": "parc",
        "lat": 48.8797,
        "lng": 2.3090,
        "description": "Rotunda and shaded alleys, 8th arr.",
    },
    {
        "id": "buttes-chaumont",
        "name": "Parc des Buttes-Chaumont",
        "category": "parc",
        "lat": 48.8809,
        "lng": 2.3828,
        "description": "Temple de la Sibylle, 19th arr.",
    },
    {
        "id": "parc-montsouris",
        "name": "Parc Montsouris",
        "category": "parc",
        "lat": 48.8225,
        "lng": 2.3381,
        "description": "Southern Paris park, 14th arr.",
    },
    {
        "id": "parc-villette",
        "name": "Parc de la Villette",
        "category": "parc",
        "lat": 48.8938,
        "lng": 2.3908,
        "description": "Grande Halle & La Géode, 19th arr.",
    },
    {
        "id": "parc-bercy",
        "name": "Parc de Bercy",
        "category": "parc",
        "lat": 48.8359,
        "lng": 2.3822,
        "description": "Gardens & Simone-de-Beauvoir footbridge, 12th arr.",
    },
    {
        "id": "bois-boulogne",
        "name": "Lac Inférieur — Bois de Boulogne",
        "category": "parc",
        "lat": 48.8625,
        "lng": 2.2610,
        "description": "Bois de Boulogne trails, 16th arr.",
    },
    {
        "id": "bois-vincennes",
        "name": "Lac Daumesnil — Bois de Vincennes",
        "category": "parc",
        "lat": 48.8315,
        "lng": 2.4112,
        "description": "Lake and pagoda in Bois de Vincennes, 12th arr.",
    },
]


def haversine_km(lat1: float, lng1: float, lat2: float, lng2: float) -> float:
    """Great-circle distance in kilometers between two WGS84 coordinates."""
    earth_radius_km = 6371.0
    phi1 = math.radians(lat1)
    phi2 = math.radians(lat2)
    dphi = math.radians(lat2 - lat1)
    dlambda = math.radians(lng2 - lng1)
    a = (
        math.sin(dphi / 2) ** 2
        + math.cos(phi1) * math.cos(phi2) * math.sin(dlambda / 2) ** 2
    )
    return 2.0 * earth_radius_km * math.atan2(math.sqrt(a), math.sqrt(1.0 - a))


def find_monuments_along_route(
    coordinates: list[list[float]],
    threshold_km: float = 0.25,
) -> list[dict[str, Any]]:
    """Return Paris monuments within threshold_km of a GeoJSON [lng, lat] LineString."""
    if not coordinates:
        return []

    step = max(1, len(coordinates) // 250)
    sampled = coordinates[::step]
    if sampled[-1] != coordinates[-1]:
        sampled.append(coordinates[-1])

    first_seen: dict[str, tuple[int, dict[str, Any]]] = {}
    for idx, (lng, lat) in enumerate(sampled):
        for monument in PARIS_MONUMENTS:
            mid = monument["id"]
            if mid in first_seen:
                continue
            if haversine_km(lat, lng, monument["lat"], monument["lng"]) <= threshold_km:
                first_seen[mid] = (idx, monument)

    ordered = sorted(first_seen.values(), key=lambda pair: pair[0])
    return [
        {
            "id": m["id"],
            "name": m["name"],
            "category": m["category"],
            "lat": m["lat"],
            "lng": m["lng"],
        }
        for _, m in ordered
    ]
