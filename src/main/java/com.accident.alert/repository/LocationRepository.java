package com.accident.alert.repository;

import com.accident.alert.entity.Location;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public interface LocationRepository extends JpaRepository<Location, Long> {

    // Get the latest location for a driver
    Optional<Location> findTopByDriverIdOrderByRecordedAtDesc(Long driverId);

    // Get latest location by device ID
    Optional<Location> findTopByDeviceIdOrderByRecordedAtDesc(String deviceId);

    // Delete old location records for a driver (keep last N via service)
    @Query("SELECT l FROM Location l WHERE l.driver.id = :driverId ORDER BY l.recordedAt DESC")
    java.util.List<Location> findAllByDriverIdOrderByRecordedAtDesc(@Param("driverId") Long driverId);
}
