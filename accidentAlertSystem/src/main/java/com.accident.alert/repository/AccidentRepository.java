package com.accident.alert.repository;

import com.accident.alert.entity.Accident;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

@Repository
public interface AccidentRepository extends JpaRepository<Accident, Long> {

    // Get all accidents for a specific driver
    List<Accident> findByDriverIdOrderByDetectedAtDesc(Long driverId);

    // Get accidents by status
    List<Accident> findByStatus(Accident.AccidentStatus status);

    // Get accidents by severity
    List<Accident> findBySeverity(Accident.AccidentSeverity severity);

    // Get recent accidents (used for dashboard/monitoring)
    List<Accident> findByDetectedAtAfterOrderByDetectedAtDesc(LocalDateTime after);

    // Get accidents where alert was sent
    List<Accident> findByAlertSentTrue();

    // Custom query: count accidents by driver
    @Query("SELECT COUNT(a) FROM Accident a WHERE a.driver.id = :driverId")
    Long countByDriverId(@Param("driverId") Long driverId);

    // Get unresolved accidents (DETECTED or CONFIRMING)
    @Query("SELECT a FROM Accident a WHERE a.status IN ('DETECTED', 'CONFIRMING') ORDER BY a.detectedAt DESC")
    List<Accident> findUnresolvedAccidents();

    /**
     * Unresolved accidents belonging to one driver.
     *
     * <p>Scoping belongs in the query, not in a stream filter afterwards. A
     * filter over the unscoped query still pulls every driver's rows - names,
     * phone numbers, live GPS - into the process before discarding them, so a
     * mistake in the filter becomes a data breach instead of a blank list. These
     * views are per-driver (ANALYSIS.md F5), so the database is asked only for
     * that driver's rows.
     */
    @Query("SELECT a FROM Accident a WHERE a.driver.id = :driverId "
            + "AND a.status IN ('DETECTED', 'CONFIRMING') ORDER BY a.detectedAt DESC")
    List<Accident> findUnresolvedAccidentsByDriverId(@Param("driverId") Long driverId);

    /**
     * Accidents that dispatched a full emergency alert, for one driver.
     *
     * @see #findUnresolvedAccidentsByDriverId for why this is a query rather
     *      than a post-filter
     */
    List<Accident> findByDriverIdAndAlertSentTrueOrderByDetectedAtDesc(Long driverId);

    /**
     * The accident already filed for a client idempotency key, if any.
     *
     * <p>This is the read side of the retry guarantee: a report that is
     * resubmitted after a 500 - the failure mode ANALYSIS.md F1 describes,
     * where the accident and the ambulance call both happened before the
     * response failed - finds its original row here instead of creating a
     * second one.
     */
    Optional<Accident> findByClientRequestId(String clientRequestId);

    /**
     * CONFIRMING accidents whose server-side confirmation deadline has passed.
     *
     * <p>The query behind the sweeper that closes ANALYSIS.md finding F2. Before
     * it, nothing on the server ever advanced a CONFIRMING accident; only the
     * phone posting TIMEOUT could, and the cases where the phone cannot post
     * anything are exactly the ones the system exists for.
     *
     * <p>Rows with a null deadline are excluded automatically by the comparison,
     * which is correct: a null deadline means the accident is not (or is no
     * longer) inside a confirmation window.
     */
    List<Accident> findByStatusAndConfirmationDeadlineBefore(
            Accident.AccidentStatus status, LocalDateTime cutoff);
}
