package com.accident.alert.service;

import com.accident.alert.dto.AccidentReportRequest;
import com.accident.alert.entity.Accident.AccidentSeverity;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.stereotype.Service;

import java.util.ArrayList;
import java.util.List;

@Service
public class AccidentSeverityService {

    /*
     * Impact magnitude is measured in G-force.
     *
     * LOW    -> impact < 5G
     * MEDIUM -> 5G <= impact < 15G
     * HIGH   -> impact >= 15G
     */

    @Value("${accident.threshold.low:5.0}")
    private double lowThreshold;

    @Value("${accident.threshold.high:15.0}")
    private double highThreshold;

    /*
     * False-positive detection configuration.
     */

    @Value("${accident.falsepositive.score-threshold:50}")
    private int suspicionThreshold;

    @Value("${accident.falsepositive.min-real-speed-kmh:8.0}")
    private double minRealCrashSpeedKmh;

    @Value("${accident.falsepositive.min-speed-drop-kmh:5.0}")
    private double minExpectedSpeedDrop;

    /**
     * Calculates accident severity from impact magnitude in G-force.
     */
    public AccidentSeverity calculateSeverity(double impactMagnitude) {

        if (impactMagnitude >= highThreshold) {
            return AccidentSeverity.HIGH;
        }

        if (impactMagnitude >= lowThreshold) {
            return AccidentSeverity.MEDIUM;
        }

        return AccidentSeverity.LOW;
    }

    /**
     * HIGH severity normally requires immediate alert.
     *
     * However, AccidentService must first check
     * false-positive suspicion before using this result.
     */
    public boolean requiresImmediateAlert(AccidentSeverity severity) {
        return severity == AccidentSeverity.HIGH;
    }

    /**
     * Calculates impact magnitude from accelerometer values.
     *
     * ax, ay, az are expected in m/s².
     *
     * Result is converted to G-force so that it matches
     * the LOW/HIGH thresholds above.
     */
    public double computeImpactMagnitude(
            Double ax,
            Double ay,
            Double az) {

        if (ax == null || ay == null || az == null) {
            return 0.0;
        }

        double magnitudeMs2 = Math.sqrt(
                ax * ax +
                        ay * ay +
                        az * az
        );

        return magnitudeMs2 / 9.81;
    }

    /**
     * Returns confirmation timeout according to severity.
     */
    public int getConfirmationTimeoutSeconds(
            AccidentSeverity severity) {

        return switch (severity) {
            case HIGH -> 0;
            case MEDIUM -> 15;
            case LOW -> 30;
        };
    }

    /**
     * Result of false-positive suspicion analysis.
     */
    public record FalsePositiveResult(
            boolean suspected,
            int score,
            List<String> reasons) {

        public String reasonSummary() {

            if (reasons.isEmpty()) {
                return "No suspicious signals";
            }

            return String.join("; ", reasons);
        }
    }

    /**
     * Calculates a suspicion score for a possible
     * dropped/thrown phone or other false detection.
     *
     * IMPORTANT:
     * This does NOT prove that the accident is false.
     * It only determines whether the event looks suspicious.
     */
    public FalsePositiveResult evaluateFalsePositive(
            AccidentReportRequest request) {

        int score = 0;

        List<String> reasons = new ArrayList<>();

        /*
         * Signal 1:
         * Free-fall immediately before impact.
         *
         * This is a strong indication that the phone
         * may have been dropped or thrown.
         */
        if (Boolean.TRUE.equals(request.getFreeFallDetected())) {

            score += 50;

            reasons.add(
                    "free-fall detected before impact"
            );
        }

        Double preSpeed = request.getPreImpactSpeedKmh();
        Double postSpeed = request.getPostImpactSpeedKmh();

        /*
         * Signal 2:
         * Vehicle speed was very low before impact.
         *
         * This is only a suspicious signal,
         * NOT proof of a false accident.
         */
        if (preSpeed != null &&
                preSpeed >= 0 &&
                preSpeed < minRealCrashSpeedKmh) {

            score += 30;

            reasons.add(
                    String.format(
                            "low pre-impact speed (%.1f km/h)",
                            preSpeed
                    )
            );
        }

        /*
         * Signal 3:
         * Vehicle was moving reasonably fast,
         * but there was almost no speed reduction
         * after the impact.
         */
        if (preSpeed != null &&
                postSpeed != null &&
                preSpeed >= 20.0 &&
                postSpeed >= 0 &&
                (preSpeed - postSpeed) < minExpectedSpeedDrop) {

            score += 30;

            reasons.add(
                    "impact without significant speed reduction"
            );
        }

        boolean suspected =
                score >= suspicionThreshold;

        return new FalsePositiveResult(
                suspected,
                score,
                reasons
        );
    }

    /**
     * Short confirmation window for suspicious
     * HIGH-severity events.
     */
    public int getRapidConfirmationTimeoutSeconds() {
        return 5;
    }
}