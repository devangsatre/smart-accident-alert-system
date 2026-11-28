package com.accident.alert.service;

import com.accident.alert.dto.AccidentDeliveryStatusResponse;
import com.accident.alert.entity.Accident;
import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.repository.AccidentRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;

import java.util.List;
import java.util.Optional;

/**
 * Answers "who was actually told, and did it work?" for one accident.
 *
 * <h2>Why this is its own service</h2>
 *
 * The delivery status read joins two sources that otherwise know nothing about
 * each other: the {@link Accident} row, which carries only a single
 * {@code alertSent} boolean, and the {@code alert_deliveries} rows written by
 * {@link AlertDeliveryTracker}, which carry one honest line per
 * (channel, recipient) attempt. The accident row cannot distinguish "every
 * contact got the SMS" from "the ambulance call was placed but Twilio refused
 * every number", and the delivery rows on their own do not say what the
 * accident's overall status is. The response needs both.
 *
 * <h2>Why it reads the repository directly rather than going through
 * {@code AccidentService}</h2>
 *
 * {@code AccidentService.getAccidentById} throws a bare {@code RuntimeException}
 * for an unknown id, which {@code GlobalExceptionHandler} turns into a 500
 * (ANALYSIS.md finding F3). A client that has just reported an accident and is
 * polling for its delivery status must be able to tell "this accident does not
 * exist" from "the status could not be read", so this method returns
 * {@link Optional#empty()} and the controller answers 404 in the standard
 * envelope instead.
 *
 * <h2>Why the accident entity never reaches the response</h2>
 *
 * {@link AccidentDeliveryStatusResponse} is built from the accident, and
 * {@code Accident.driver} is a lazy {@code @ManyToOne} with
 * {@code spring.jpa.open-in-view=false}. Serialising the entity is exactly
 * finding F1, and a status endpoint that 500s would repeat that mistake in the
 * one screen that exists to report the truth about an emergency. The DTO reads
 * only scalar fields that are loaded when the row is fetched.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class DeliveryStatusService {

    /** Reads the accident's scalar fields; never its lazy associations. */
    private final AccidentRepository accidentRepository;

    /** The only reader of the recorded delivery attempts. */
    private final AlertDeliveryTracker deliveryTracker;

    /**
     * The delivery status for [accidentId], or empty when no such accident
     * exists.
     *
     * An accident that exists but has no recorded attempts yet is a present
     * status with `hasAttempts == false` and an empty list - the honest answer
     * for a LOW-severity accident still waiting on the driver, and deliberately
     * not an empty {@link Optional}: "nothing has been attempted" and "there is
     * no such accident" are different questions.
     *
     * If the delivery bookkeeping cannot be read, {@link
     * AlertDeliveryTracker#deliveriesFor} already degrades to an empty list and
     * logs, so this still reports the accident's own status rather than
     * failing. That is the deliberate direction: a status screen that says
     * "nothing recorded" is more useful during an incident than one that shows
     * an error.
     */
    public Optional<AccidentDeliveryStatusResponse> statusFor(Long accidentId) {
        if (accidentId == null) {
            return Optional.empty();
        }

        Optional<Accident> accident = accidentRepository.findById(accidentId);

        if (accident.isEmpty()) {
            log.info("Delivery status requested for unknown accident {}", accidentId);
            return Optional.empty();
        }

        List<AlertDelivery> deliveries = deliveryTracker.deliveriesFor(accidentId);

        return Optional.of(AccidentDeliveryStatusResponse.from(accident.get(), deliveries));
    }
}
