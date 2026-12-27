"""Unit and API tests for the Verti FastAPI backend (with stubbed ffmpeg and score_ride)."""

from __future__ import annotations

from pathlib import Path

from fastapi.testclient import TestClient

from backend.app import create_app
from backend.media_pipeline import RideScoreResult, TranscodeResult, score_rodeo_video


def _make_stub_transcoder(calls: list[dict[str, Path]]):
    def _stub_transcode(
        input_path: Path,
        output_video_path: Path,
        thumbnail_path: Path,
    ) -> TranscodeResult:
        calls.append(
            {
                "input": input_path,
                "output_video": output_video_path,
                "thumbnail": thumbnail_path,
            }
        )
        output_video_path.parent.mkdir(parents=True, exist_ok=True)
        thumbnail_path.parent.mkdir(parents=True, exist_ok=True)
        output_video_path.write_bytes(b"\x00\x00\x00\x18ftypmp42stub-video")
        thumbnail_path.write_bytes(b"\xff\xd8\xff\xe0stub-jpeg")
        return TranscodeResult(
            output_video_path=output_video_path,
            thumbnail_path=thumbnail_path,
            duration_ms=14500,
        )

    return _stub_transcode


def _make_stub_rodeo_scorer(calls: list[Path]):
    def _stub_scorer(video_path: Path) -> RideScoreResult:
        calls.append(video_path)
        return RideScoreResult(
            content_score=0.91,
            content_metrics={"motionEnergy": 0.94, "peakShake": 0.87},
        )

    return _stub_scorer


def test_get_feed_pagination_and_topic_filtering(tmp_path: Path) -> None:
    app = create_app(
        db_path=tmp_path / "verti.db",
        media_dir=tmp_path / "media",
        uploads_dir=tmp_path / "uploads",
    )
    db = app.state.db

    # Seed 5 videos across topics with deterministic timestamps.
    for idx in range(5):
        topics = ["rodeo"] if idx % 2 == 0 else ["gaming"]
        db.insert_video(
            video_id=f"vid_{idx:03d}",
            author=f"creator_{idx}",
            caption=f"Clip #{idx}",
            topics=topics,
            playback_url=f"/media/clips/vid_{idx:03d}.mp4",
            thumbnail_url=f"/media/thumbs/vid_{idx:03d}.jpg",
            duration_ms=15000 + idx * 1000,
            content_score=0.2 * idx,
            content_metrics={"motionEnergy": 0.1 * idx},
            likes=10 + idx,
            saves=idx,
            published_at=f"2026-12-26T1{idx}:00:00Z",
        )

    with TestClient(app) as client:
        # Page 1 of all videos (limit=2).
        page1 = client.get("/feed", params={"limit": 2})
        assert page1.status_code == 200
        body1 = page1.json()
        assert len(body1["items"]) == 2
        assert body1["next_cursor"] == "2"

        first = body1["items"][0]
        assert first["id"] == "vid_004"
        assert first["url"] == "http://testserver/media/clips/vid_004.mp4"
        assert first["thumbnailUrl"] == "http://testserver/media/thumbs/vid_004.jpg"
        assert first["durationMs"] == 19000
        assert first["contentScore"] == 0.8
        assert first["contentMetrics"] == {"motionEnergy": 0.4}
        assert first["topics"] == ["rodeo"]

        # Page 2 -> Page 3 until next_cursor is None.
        page2 = client.get("/feed", params={"limit": 2, "cursor": body1["next_cursor"]})
        assert page2.status_code == 200
        body2 = page2.json()
        assert [item["id"] for item in body2["items"]] == ["vid_002", "vid_001"]
        assert body2["next_cursor"] == "4"

        page3 = client.get("/feed", params={"limit": 2, "cursor": body2["next_cursor"]})
        assert page3.status_code == 200
        body3 = page3.json()
        assert [item["id"] for item in body3["items"]] == ["vid_000"]
        assert body3["next_cursor"] is None

        # Topic-filtered query returns only rodeo videos (vid_004, vid_002, vid_000).
        rodeo_page1 = client.get("/feed", params={"topic": "rodeo", "limit": 2})
        assert rodeo_page1.status_code == 200
        rodeo_body1 = rodeo_page1.json()
        assert [item["id"] for item in rodeo_body1["items"]] == ["vid_004", "vid_002"]
        assert rodeo_body1["next_cursor"] == "2"

        rodeo_page2 = client.get(
            "/feed",
            params={
                "topic": "rodeo",
                "limit": 2,
                "cursor": rodeo_body1["next_cursor"],
            },
        )
        assert rodeo_page2.status_code == 200
        assert [item["id"] for item in rodeo_page2.json()["items"]] == ["vid_000"]
        assert rodeo_page2.json()["next_cursor"] is None


def test_post_events_persists_telemetry_and_updates_counters(tmp_path: Path) -> None:
    app = create_app(
        db_path=tmp_path / "verti.db",
        media_dir=tmp_path / "media",
        uploads_dir=tmp_path / "uploads",
    )
    db = app.state.db
    db.insert_video(
        video_id="vid_evt",
        author="tester",
        caption="Telemetry clip",
        topics=["gaming"],
        playback_url="/media/clips/vid_evt.mp4",
        likes=5,
        saves=2,
    )

    with TestClient(app) as client:
        res_watch = client.post(
            "/events",
            json={
                "video_id": "vid_evt",
                "event_type": "watch_time_ms",
                "watch_time_ms": 12400,
            },
        )
        assert res_watch.status_code == 201
        assert res_watch.json()["watch_time_ms"] == 12400

        res_like = client.post(
            "/events",
            json={"video_id": "vid_evt", "event_type": "liked"},
        )
        assert res_like.status_code == 201

        res_save = client.post(
            "/events",
            json={"video_id": "vid_evt", "event_type": "saved"},
        )
        assert res_save.status_code == 201

        res_completed = client.post(
            "/events",
            json={
                "video_id": "vid_evt",
                "event_type": "completed",
                "watch_time_ms": 15000,
            },
        )
        assert res_completed.status_code == 201

        # Unknown video returns 404.
        res_missing = client.post(
            "/events",
            json={"video_id": "does_not_exist", "event_type": "liked"},
        )
        assert res_missing.status_code == 404

    events = db.list_events("vid_evt")
    assert [e["event_type"] for e in events] == [
        "watch_time_ms",
        "liked",
        "saved",
        "completed",
    ]
    assert events[0]["watch_time_ms"] == 12400

    video_row = db.get_video_raw("vid_evt")
    assert video_row is not None
    assert video_row["likes"] == 6
    assert video_row["saves"] == 3


def test_post_videos_upload_runs_stubbed_pipeline_and_rodeo_scorer(
    tmp_path: Path,
) -> None:
    transcode_calls: list[dict[str, Path]] = []
    scorer_calls: list[Path] = []

    app = create_app(
        db_path=tmp_path / "verti.db",
        media_dir=tmp_path / "media",
        uploads_dir=tmp_path / "uploads",
        transcode_fn=_make_stub_transcoder(transcode_calls),
        rodeo_scorer_fn=_make_stub_rodeo_scorer(scorer_calls),
    )

    with TestClient(app) as client:
        reg = client.post(
            "/auth/register", json={"username": "uploader", "password": "password123"}
        )
        auth = {"Authorization": f"Bearer {reg.json()['token']}"}
        # 1. Upload a rodeo clip -> should invoke stubbed transcoder AND rodeo scorer.
        rodeo_resp = client.post(
            "/videos/upload",
            data={
                "caption": "Mechanical bull high torque spin",
                "topics": "rodeo, gaming",
            },
            headers=auth,
            files={"file": ("ride.mp4", b"raw-upload-bytes", "video/mp4")},
        )
        assert rodeo_resp.status_code == 202
        rodeo_payload = rodeo_resp.json()
        rodeo_id = rodeo_payload["video_id"]
        assert rodeo_payload["job_id"] == rodeo_id
        assert rodeo_payload["status"] == "queued"
        assert rodeo_payload["topics"] == ["rodeo", "gaming"]

        assert len(transcode_calls) == 1
        assert len(scorer_calls) == 1

        # Feed should now expose the processed rodeo clip with populated score/metrics.
        feed_resp = client.get("/feed", params={"topic": "rodeo"})
        assert feed_resp.status_code == 200
        items = feed_resp.json()["items"]
        assert len(items) == 1
        item = items[0]
        assert item["id"] == rodeo_id
        assert item["contentScore"] == 0.91
        assert item["contentMetrics"] == {"motionEnergy": 0.94, "peakShake": 0.87}
        assert item["durationMs"] == 14500

        # Static media endpoints serve both transcoded clip and poster thumbnail.
        clip_resp = client.get(f"/media/clips/{rodeo_id}.mp4")
        assert clip_resp.status_code == 200
        assert clip_resp.content.startswith(b"\x00\x00\x00\x18ftypmp42")

        thumb_resp = client.get(f"/media/thumbs/{rodeo_id}.jpg")
        assert thumb_resp.status_code == 200
        assert thumb_resp.content.startswith(b"\xff\xd8\xff\xe0")

        # 2. Upload a non-rodeo clip -> invokes transcoder, skips rodeo scorer.
        vr_resp = client.post(
            "/videos/upload",
            data={
                "caption": "OpenXR hand tracking demo",
                "topics": '["vr"]',
            },
            headers=auth,
            files={"file": ("vr_demo.mp4", b"raw-vr-bytes", "video/mp4")},
        )
        assert vr_resp.status_code == 202
        vr_id = vr_resp.json()["video_id"]
        assert len(transcode_calls) == 2
        assert len(scorer_calls) == 1

        vr_feed = client.get("/feed", params={"topic": "vr"}).json()["items"]
        assert len(vr_feed) == 1
        assert vr_feed[0]["id"] == vr_id
        assert vr_feed[0]["contentScore"] == 0.0
        assert vr_feed[0]["contentMetrics"] == {}


def test_score_rodeo_video_fallback_when_script_missing_or_opencv_absent(
    tmp_path: Path,
) -> None:
    dummy_video = tmp_path / "dummy.mp4"
    dummy_video.write_bytes(b"0000")

    # Missing tools/score_ride.py safely falls back to 0.0.
    missing_result = score_rodeo_video(
        dummy_video,
        script_path=tmp_path / "missing_score_ride.py",
    )
    assert missing_result.content_score == 0.0
    assert missing_result.content_metrics == {}

    # Script that raises ImportError (e.g., OpenCV missing) safely falls back to 0.0.
    broken_script = tmp_path / "score_ride_no_cv2.py"
    broken_script.write_text("import cv2_nonexistent_pkg\n", encoding="utf-8")
    fallback_result = score_rodeo_video(dummy_video, script_path=broken_script)
    assert fallback_result.content_score == 0.0
    assert fallback_result.content_metrics == {}
