import 'dart:math' as math;

enum ForecastHorizon { month, quarter, year }

class MonthlyMetric {
  final String month;
  final double revenue;
  final double expenses;
  final double cogs;
  // Stock lost or damaged, less stock found; a cost like COGS.
  final double stockLosses;
  final double profit;

  MonthlyMetric({
    required this.month,
    required this.revenue,
    required this.expenses,
    required this.cogs,
    this.stockLosses = 0,
    required this.profit,
  });
}

class ForecastResult {
  final List<double> projectedRevenue;
  final List<double> projectedExpenses;
  final List<double> projectedProfit;
  final List<String> labels;
  final String method;
  final String confidenceLevel;
  final String confidenceNote;
  final int dataMonths;

  const ForecastResult({
    required this.projectedRevenue,
    required this.projectedExpenses,
    required this.projectedProfit,
    required this.labels,
    required this.method,
    required this.confidenceLevel,
    required this.confidenceNote,
    required this.dataMonths,
  });
}

class ForecastingEngine {
  static int _periodCount(ForecastHorizon horizon) {
    switch (horizon) {
      case ForecastHorizon.month:
        return 1;
      case ForecastHorizon.quarter:
        return 3;
      case ForecastHorizon.year:
        return 12;
    }
  }

  static ({String level, String note}) _confidence(int months) {
    if (months < 2) {
      return (
        level: 'Very Low',
        note: 'Only $months month of data — projection is unreliable',
      );
    } else if (months < 4) {
      return (
        level: 'Low',
        note: '$months months of data — trend is highly uncertain',
      );
    } else if (months < 8) {
      return (
        level: 'Moderate',
        note: '$months months of data — reasonable short-term estimate',
      );
    } else if (months < 12) {
      return (
        level: 'Good',
        note: '$months months of data — seasonality not yet detected',
      );
    } else {
      return (
        level: 'High',
        note: '$months months of data — seasonality detection active',
      );
    }
  }

  // Simple moving average over last `window` points
  static List<double> _movingAverage(List<double> data, int window, int periods) {
    if (data.isEmpty) return List.filled(periods, 0);
    final w = math.min(window, data.length);
    final avg = data.sublist(data.length - w).reduce((a, b) => a + b) / w;
    return List.filled(periods, avg);
  }

  // Ordinary least-squares linear regression forecast
  static List<double> _linearRegressionForecast(
      List<double> data, int periods) {
    final n = data.length;
    if (n < 2) {
      final last = n > 0 ? data.last : 0.0;
      return List.filled(periods, last < 0 ? 0.0 : last);
    }

    double sumX = 0, sumY = 0, sumXY = 0, sumX2 = 0;
    for (int i = 0; i < n; i++) {
      sumX += i;
      sumY += data[i];
      sumXY += i * data[i];
      sumX2 += i * i;
    }
    final denom = n * sumX2 - sumX * sumX;
    final slope = denom != 0 ? (n * sumXY - sumX * sumY) / denom : 0;
    final intercept = (sumY - slope * sumX) / n;

    return List.generate(periods, (i) {
      final projected = intercept + slope * (n + i);
      return projected < 0 ? 0 : projected;
    });
  }

  // Seasonal adjustment using monthly indices (requires >=12 data points)
  static List<double> _seasonalForecast(
      List<double> data, int periods, int futurePeriodStart) {
    final n = data.length;
    if (n < 12) return _linearRegressionForecast(data, periods);

    // Compute seasonal indices from the last 12 months
    final recent12 = data.sublist(n - 12);
    final avg12 = recent12.reduce((a, b) => a + b) / 12;
    final indices = avg12 > 0
        ? recent12.map((v) => v / avg12).toList()
        : List.filled(12, 1.0);

    final trend = _linearRegressionForecast(data, periods);
    return List.generate(periods, (i) {
      final seasonIdx = (futurePeriodStart + i) % 12;
      return trend[i] * indices[seasonIdx];
    });
  }

  static ForecastResult forecast(
      List<MonthlyMetric> history, ForecastHorizon horizon) {
    final periods = _periodCount(horizon);
    final n = history.length;
    final confidence = _confidence(n);

    final revenues = history.map((m) => m.revenue).toList();
    final expenses = history.map((m) => m.expenses + m.cogs + m.stockLosses).toList();

    String method;
    List<double> projRev, projExp, projPro;

    if (n >= 12) {
      method =
          'Seasonal regression (${n}mo of data, monthly indices computed from last 12 months)';
      final startMonth = n;
      projRev = _seasonalForecast(revenues, periods, startMonth);
      projExp = _seasonalForecast(expenses, periods, startMonth);
      projPro = List.generate(
          periods, (i) => projRev[i] - projExp[i]);
    } else if (n >= 3) {
      method =
          'Linear regression over $n months of data';
      projRev = _linearRegressionForecast(revenues, periods);
      projExp = _linearRegressionForecast(expenses, periods);
      projPro = List.generate(
          periods, (i) => projRev[i] - projExp[i]);
    } else {
      method =
          'Moving average over ${math.min(n, 3)} months (insufficient data for trend)';
      projRev = _movingAverage(revenues, 3, periods);
      projExp = _movingAverage(expenses, 3, periods);
      projPro = List.generate(
          periods, (i) => projRev[i] - projExp[i]);
    }

    final labels = _generateLabels(periods);

    return ForecastResult(
      projectedRevenue: projRev,
      projectedExpenses: projExp,
      projectedProfit: projPro,
      labels: labels,
      method: method,
      confidenceLevel: confidence.level,
      confidenceNote: confidence.note,
      dataMonths: n,
    );
  }

  static List<String> _generateLabels(int periods) {
    final now = DateTime.now();
    return List.generate(periods, (i) {
      final dt = DateTime(now.year, now.month + 1 + i, 1);
      const months = [
        'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
        'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
      ];
      return '${months[dt.month - 1]} ${dt.year}';
    });
  }

  static double computeBusinessValue({
    required double stockValue,
    required double cashPosition,
    required double receivablesBalance,
    // Investments and business saving.
    double capitalPlaced = 0,
    required double assetValue,
    required double payablesBalance,
    required double projectedNetProfit,
  }) {
    return stockValue +
        cashPosition +
        receivablesBalance +
        capitalPlaced +
        assetValue -
        payablesBalance +
        projectedNetProfit;
  }
}
