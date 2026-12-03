package com.accident.alert.repository;

import com.accident.alert.entity.Driver;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.stereotype.Repository;

import java.util.Optional;

@Repository
public interface DriverRepository extends JpaRepository<Driver, Long> {

    Optional<Driver> findByEmail(String email);

    Optional<Driver> findByPhone(String phone);

    Optional<Driver> findByDeviceId(String deviceId);

    boolean existsByEmail(String email);

    boolean existsByPhone(String phone);

    boolean existsByDeviceId(String deviceId);

    /**
     * Whether {@code phone} already belongs to a driver other than {@code id}.
     *
     * <p>Exists for the profile update path. {@code phone} is
     * {@code unique = true} on the entity, so a driver saving their own
     * unchanged number must not collide with themselves - which is exactly
     * what {@code existsByPhone} alone would report. Excluding the caller's
     * row is what separates "somebody else has this number" from "this is
     * still my number".
     */
    boolean existsByPhoneAndIdNot(String phone, Long id);
}
