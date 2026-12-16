.pragma library

// Fritsch-Carlson Monotone Cubic Hermite spline.
// Produces smooth cubic Bezier segments that never overshoot below maxY or above minY.
function monotoneCubicSegments(points, minY, maxY) {
  if (!points || points.length < 2) return []
  var pointCount = points.length

  function clampY(yValue) {
    if (minY !== undefined && yValue < minY) return minY
    if (maxY !== undefined && yValue > maxY) return maxY
    return yValue
  }

  var segmentWidths = []
  var segmentHeights = []
  var slopes = []
  for (var segIdx = 0; segIdx < pointCount - 1; segIdx++) {
    var width = Math.max(0.0001, points[segIdx + 1].x - points[segIdx].x)
    var height = points[segIdx + 1].y - points[segIdx].y
    segmentWidths.push(width)
    segmentHeights.push(height)
    slopes.push(height / width)
  }

  var tangents = [slopes[0]]
  for (var ptIdx = 1; ptIdx < pointCount - 1; ptIdx++) {
    if (slopes[ptIdx - 1] * slopes[ptIdx] <= 0) {
      tangents.push(0)
    } else {
      tangents.push((slopes[ptIdx - 1] + slopes[ptIdx]) * 0.5)
    }
  }
  tangents.push(slopes[pointCount - 2])

  for (var checkIdx = 0; checkIdx < pointCount - 1; checkIdx++) {
    if (Math.abs(slopes[checkIdx]) < 1e-6) {
      tangents[checkIdx] = 0
      tangents[checkIdx + 1] = 0
    } else {
      var startSlopeRatio = tangents[checkIdx] / slopes[checkIdx]
      var endSlopeRatio = tangents[checkIdx + 1] / slopes[checkIdx]
      var squaredRatioSum = startSlopeRatio * startSlopeRatio + endSlopeRatio * endSlopeRatio
      if (squaredRatioSum > 9) {
        var scaleFactor = 3 / Math.sqrt(squaredRatioSum)
        tangents[checkIdx] = scaleFactor * startSlopeRatio * slopes[checkIdx]
        tangents[checkIdx + 1] = scaleFactor * endSlopeRatio * slopes[checkIdx]
      }
    }
  }

  var segments = []
  for (var outIdx = 0; outIdx < pointCount - 1; outIdx++) {
    var segmentWidth = segmentWidths[outIdx]
    var currPoint = points[outIdx]
    var nextPoint = points[outIdx + 1]
    segments.push({
      c1x: currPoint.x + segmentWidth / 3,
      c1y: clampY(currPoint.y + (tangents[outIdx] * segmentWidth) / 3),
      c2x: nextPoint.x - segmentWidth / 3,
      c2y: clampY(nextPoint.y - (tangents[outIdx + 1] * segmentWidth) / 3),
      x: nextPoint.x,
      y: nextPoint.y
    })
  }
  return segments
}
