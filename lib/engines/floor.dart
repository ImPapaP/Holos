import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter/material.dart';

import 'detector.dart';

/// Floor (walkable ground) finder, based on appearance-based obstacle detection
/// (Ulrich & Nourbakhsh, 2000): the patch of ground right in front of the user's feet
/// is taken as a sample of "floor", and every part of the image that looks like it
/// (similar colour and brightness) and is connected to it from the bottom is floor.
/// Anything that breaks that region (a box, a hole, a curb edge, a wall) is not floor.
///
/// It runs on a tiny grid (about 27 x 48 cells) built from the camera frame, so it costs
/// well under a millisecond and needs no extra AI model.
class FloorMap {
  final int cols, rows;
  final Float32List level; // 0..1 per cell, smoothed over frames; > 0.5 = floor
  FloorMap(this.cols, this.rows) : level = Float32List(cols * rows);

  bool isFloor(int c, int r) => level[r * cols + c] > 0.5;

  /// How far up the middle of the image the floor reaches (0 = none, 1 = whole height).
  /// A short reach means something is blocking the path ahead.
  double get reachAhead {
    final c0 = (cols * 0.4).floor(), c1 = (cols * 0.6).ceil();
    var top = rows;
    for (var r = rows - 1; r >= 0; r--) {
      var any = false;
      for (var c = c0; c < c1; c++) {
        if (isFloor(c, r)) any = true;
      }
      if (!any) break;
      top = r;
    }
    return 1 - top / rows;
  }
}

class FloorFinder {
  FloorMap? map;

  /// rgb: upright image, cols x rows x 3 (uint8). obstacles: normalized boxes from the detector.
  FloorMap update(Uint8List rgb, int cols, int rows, List<Det> obstacles) {
    var m = map;
    if (m == null || m.cols != cols || m.rows != rows) m = map = FloorMap(cols, rows);
    final n = cols * rows;
    final cr = Float32List(n), cg = Float32List(n), y = Float32List(n);
    for (var i = 0; i < n; i++) {
      final r = rgb[i * 3], g = rgb[i * 3 + 1], b = rgb[i * 3 + 2];
      final s = r + g + b + 1.0;
      cr[i] = r / s;
      cg[i] = g / s;
      y[i] = (r * 299 + g * 587 + b * 114) / 1000;
    }
    bool inObstacle(int c, int r) {
      final x = (c + 0.5) / cols, yy = (r + 0.5) / rows;
      for (final d in obstacles) {
        if (d.box.contains(Offset(x, yy))) return true;
      }
      return false;
    }

    // 1) Sample the ground right in front of the feet (bottom middle of the image).
    double sCr = 0, sCg = 0, sY = 0, qCr = 0, qCg = 0, qY = 0;
    var k = 0;
    for (var r = (rows * 0.82).floor(); r < rows; r++) {
      for (var c = (cols * 0.3).floor(); c < (cols * 0.7).ceil(); c++) {
        if (inObstacle(c, r)) continue;
        final i = r * cols + c;
        sCr += cr[i];
        sCg += cg[i];
        sY += y[i];
        qCr += cr[i] * cr[i];
        qCg += cg[i] * cg[i];
        qY += y[i] * y[i];
        k++;
      }
    }
    final like = List<bool>.filled(n, false);
    if (k >= 4) {
      final mCr = sCr / k, mCg = sCg / k, mY = sY / k;
      final dC = max(0.03, 2.5 * sqrt(max(0, qCr / k - mCr * mCr) + max(0, qCg / k - mCg * mCg)));
      final dY = max(28.0, 2.5 * sqrt(max(0, qY / k - mY * mY)));
      // 2) Cells that look like that sample.
      for (var r = 0; r < rows; r++) {
        for (var c = 0; c < cols; c++) {
          final i = r * cols + c;
          like[i] = (cr[i] - mCr).abs() < dC && (cg[i] - mCg).abs() < dC && (y[i] - mY).abs() < dY && !inObstacle(c, r);
        }
      }
    }
    // 3) Keep only floor connected to the bottom edge (the ground can't float), and not above ~30% of the height.
    final floor = List<bool>.filled(n, false);
    final stack = <int>[];
    final topRow = (rows * 0.3).floor();
    for (var c = 0; c < cols; c++) {
      final i = (rows - 1) * cols + c;
      if (like[i]) {
        floor[i] = true;
        stack.add(i);
      }
    }
    while (stack.isNotEmpty) {
      final i = stack.removeLast();
      final r = i ~/ cols, c = i % cols;
      for (final j in [if (r > topRow) i - cols, if (r < rows - 1) i + cols, if (c > 0) i - 1, if (c < cols - 1) i + 1]) {
        if (like[j] && !floor[j]) {
          floor[j] = true;
          stack.add(j);
        }
      }
    }
    // 4) Smooth over frames so the yellow area doesn't flicker.
    for (var i = 0; i < n; i++) {
      m.level[i] = m.level[i] * 0.6 + (floor[i] ? 0.4 : 0);
    }
    return m;
  }
}

/// Colours of the two highlights on the camera view.
const floorYellow = Color(0xFFFFD23F);
const obstacleRed = Color(0xFFFF3B30);
