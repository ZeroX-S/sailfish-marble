#include <QImage>
#include <QVector>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

static char colour(QRgb pixel)
{
    const int r = qRed(pixel), g = qGreen(pixel), b = qBlue(pixel);
    if (qMin(r, g) > 55 && qMin(r, g) - b > 35 && qMin(r, g) * 2 > qMax(r, g)) return 'Y';
    if (r - qMax(g, b) > 55) return 'R';
    if (g - qMax(r, b) > 55) return 'G';
    if (b - qMax(r, g) > 55) return 'B';
    return '-';
}

static QPair<int, int> span(const QVector<int> &density)
{
    const int peak = *std::max_element(density.cbegin(), density.cend());
    const int threshold = (2 * peak + 2) / 3;
    if (peak == 0)
        return {};
    const auto solid = [threshold](int count) { return count >= threshold; };
    const auto left = std::find_if(density.cbegin(), density.cend(), solid);
    const auto right = std::find_if(density.crbegin(), density.crend(), solid);
    return {int(left - density.cbegin()), int(density.crend() - right)};
}

static int median(QVector<int> &values)
{
    auto middle = values.begin() + values.size() / 2;
    std::nth_element(values.begin(), middle, values.end());
    return *middle;
}

static QPair<int, int> croppedHeight(const QImage &image, const QPair<int, int> &x)
{
    // Stock camera controls tint and darken the lower part of the image.
    // Compare the two halves of each scan line to cancel the common tint.
    const int width = x.second - x.first;
    const int span = width / 5;
    QVector<int> r(span), g(span), b(span);
    QPair<int, int> longest;
    int begin = 0, end = -image.height();
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        int rgb[2][3];
        for (int side = 0; side < 2; ++side) {
            const int start = x.first + width * (side ? 65 : 15) / 100;
            for (int i = 0; i < span; ++i) {
                r[i] = qRed(line[start + i]);
                g[i] = qGreen(line[start + i]);
                b[i] = qBlue(line[start + i]);
            }
            rgb[side][0] = median(r);
            rgb[side][1] = median(g);
            rgb[side][2] = median(b);
        }
        int difference = 0;
        for (int c = 0; c < 3; ++c)
            difference = qMax(difference, std::abs(rgb[0][c] - rgb[1][c]));
        if (difference >= 18) {
            if (y - end > image.height() / 40)
                begin = y;
            end = y + 1;
            if (end - begin > longest.second - longest.first)
                longest = {begin, end};
        }
    }
    return longest;
}

static bool check_zoom_marker(const QImage &image, const QRect &box, bool portrait,
                              double zoom, const char *name)
{
    // Cyan marker bounds in full sensor coordinates. Locate the rendered
    // patch independently and compare its size and position after rotation.
    const double sensor[] = {1810 / 4000.0, 1350 / 3000.0, 1940 / 4000.0, 1455 / 3000.0};
    double expected[4];
    if (portrait) {
        expected[0] = 1 - sensor[3];
        expected[1] = sensor[0];
        expected[2] = 1 - sensor[1];
        expected[3] = sensor[2];
    } else {
        std::copy(sensor, sensor + 4, expected);
    }
    for (double &edge : expected) edge = 0.5 + (edge - 0.5) * zoom;

    const QRect search = portrait
        ? QRect(box.x() + box.width() / 2, box.y() + box.height() / 4, box.width() / 4, box.height() / 4)
        : QRect(box.x() + box.width() / 4, box.y() + box.height() / 4, box.width() / 4, box.height() / 4);
    QRect marker;
    int pixels = 0;
    for (int y = search.top(); y <= search.bottom(); ++y) {
        for (int x = search.left(); x <= search.right(); ++x) {
            const QRgb pixel = image.pixel(x, y);
            if (qMin(qGreen(pixel), qBlue(pixel)) > qRed(pixel) + 65) {
                marker |= QRect(x, y, 1, 1);
                ++pixels;
            }
        }
    }
    const double actual[] = {
        double(marker.x() - box.x()) / box.width(), double(marker.y() - box.y()) / box.height(),
        double(marker.x() + marker.width() - box.x()) / box.width(),
        double(marker.y() + marker.height() - box.y()) / box.height(),
    };
    bool passed = pixels > 30 && pixels * 4 >= marker.width() * marker.height() * 3;
    for (int i = 0; i < 4; ++i)
        passed &= std::abs(actual[i] - expected[i]) <= 0.015;
    printf("camera_zoom_pixels=%s|zoom=%.1f|bounds=%.4f,%.4f,%.4f,%.4f|area=%.5f|result=%s\n",
        name, zoom, actual[0], actual[1], actual[2], actual[3],
        (actual[2] - actual[0]) * (actual[3] - actual[1]), passed ? "passed" : "failed");
    return passed;
}

int main(int argc, char **argv)
{
    if ((argc != 5 && argc != 6) || std::strlen(argv[2]) != 4) return 2;
    const QImage loaded(argv[4]);
    if (loaded.isNull()) return 1;
    const QImage image = loaded.convertToFormat(QImage::Format_RGB32);
    QVector<int> columns(image.width());
    for (int y = 0; y < image.height(); ++y) {
        const auto *line = reinterpret_cast<const QRgb *>(image.constScanLine(y));
        for (int x = 0; x < image.width(); ++x) {
            if (colour(line[x]) != '-')
                ++columns[x];
        }
    }
    const auto x = span(columns);
    const int width = x.second - x.first;
    if (width < 100) return 1;
    const auto y = croppedHeight(image, x);
    const int height = y.second - y.first;
    const double expected = std::atof(argv[3]);
    if (height < 100 || expected < 0) return 1;

    bool passed = expected == 0 || std::abs((double(width) / height) / expected - 1) < 0.035;
    if (expected > 0 && expected < 1)
        passed &= height > width;
    printf("camera_pixels=%s|screen=%dx%d|box=%d,%d,%dx%d|aspect=%.5f|corners=%s|matches=",
        argv[1], image.width(), image.height(), x.first, y.first, width, height,
        double(width) / height, argv[2]);
    for (int i = 0; i < 4; ++i) {
        const int left = x.first + width * (i % 2 ? 64 : 20) / 100;
        const int top = y.first + height * (i >= 2 ? 61 : 20) / 100;
        int matches = 0, samples = 0;
        for (int row = top; row < top + height * 13 / 100; row += 2) {
            for (int col = left; col < left + width * 13 / 100; col += 2) {
                matches += colour(image.pixel(col, row)) == argv[2][i];
                ++samples;
            }
        }
        passed &= matches * 4 >= samples * 3;
        printf("%s%d/%d", i ? "," : "", matches, samples);
    }
    printf("|result=%s\n", passed ? "passed" : "failed");
    if (argc == 6)
        passed &= check_zoom_marker(image, QRect(x.first, y.first, width, height),
            expected < 1.0, std::atof(argv[5]), argv[1]);
    return !passed;
}
