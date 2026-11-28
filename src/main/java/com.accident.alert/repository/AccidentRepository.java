package com.accident.alert.repository;

import com.accident.alert.entity.Accident;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDateTime;
import java.util.List;

@Repository
public interface AccidentRepository extends JpaRepository<Accident , Long> {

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
}
