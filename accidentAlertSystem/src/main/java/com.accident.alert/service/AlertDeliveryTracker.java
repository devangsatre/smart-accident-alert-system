package com.accident.alert.service;

import com.accident.alert.entity.AlertChannel;
import com.accident.alert.entity.AlertDelivery;
import com.accident.alert.entity.AlertDeliveryOutcome;
import com.accident.alert.repository.AlertDeliveryRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;

/**
 * Records what the alert dispatcher did, and refuses to do it twice.
 *
 * Two responsibilities, and they belong together because both are about the
 * (accident, channel, recipient) identity of one delivery:
 *
 * * **Dedupe.** {@link #hasBeenSent} answers "has this contact already been told
 *   about this accident on this channel?". {@code AlertService} asks before it
 *   calls a provider, so a second dispatch for the same accident - a retried
 *   request, a double-submitted safety-net path, a re-run after a 5xx -
 *   messages nobody twice. The database's unique constraint is the backstop for
 *   two threads that ask at the same instant.
 * * **Record.** {@link #recordAttempt} writes the outcome for that same triple.
 *   It updates an existing row rather than inserting a second one, so the status
 *   surface has one honest line per recipient instead of contradicting itself.
 *
 * Failure here must never break the alert itself. If the bookkeeping throws - the
 * database is down, a constraint fires in a way not anticipated - a driver's
 * ambulance call is far more important than the log of it, so every write is
 * guarded and the exception is logged rather than propagated.
 */
@Slf4j
@Service
@RequiredArgsConstructor
public class AlertDeliveryTracker {

    /** The column's documented limit, enforced here so a save cannot be lost. */
    private static final int MAX_DETAIL_LENGTH = 1000;

    private final AlertDeliveryRepository deliveryRepository;

    /**
     * Whether [recipient] has already been successfully sent this accident on
     * [channel].
     *
     * Only a {@link AlertDeliveryOutcome#SENT} row counts. A failed attempt must
     * be allowed to be retried - otherwise one transient Twilio outage would
     * permanently silence a contact - and a skipped one carries its own reason
     * that a later dispatch may no longer apply to.
     *
     * A repository failure is reported as "not sent yet". That is the safe
     * direction to err in: a duplicate message is a nuisance, a message that was
     * never sent because the check threw is a person who was never warned.
     */
    public boolean hasBeenSent(Long accidentId, AlertChannel channel, String recipient) {
        if (accidentId == null || channel == null || recipient == null || recipient.isBlank()) {
            return false;
        }

        try {
            Optional<AlertDelivery> existing = deliveryRepository
                    .findFirstByAccidentIdAndChannelAndRecipient(accidentId, channel, recipient);

            return existing
                    .map(delivery -> delivery.getOutcome() == AlertDeliveryOutcome.SENT)
                    .orElse(false);

        } catch (RuntimeException e) {
            log.error("⚠️ Could not check delivery history for accident {} on {}: {}",
                    accidentId, channel, e.getMessage());
            return false;
        }
    }

    /**
     * Writes [result] as the outcome of one attempt, replacing any previous row
     * for the same (accident, channel, recipient).
     *
     * Returns the saved row, or null when the bookkeeping itself failed. Null is
     * deliberately not thrown: the caller is in the middle of dispatching an
     * emergency and has nothing useful to do with an exception about a log entry.
     *
     * <h2>Why this runs in its own transaction</h2>
     *
     * `REQUIRES_NEW`, not the default `REQUIRED`. The caller is
     * `AlertService`, running inside the accident report's transaction, and the
     * promise this class makes - "a failure here never breaks the alert" - is
     * only keepable if the failure cannot reach that transaction. Under
     * `REQUIRED` it would: a `DataIntegrityViolationException` on the unique key
     * marks the *shared* transaction rollback-only, and swallowing it here would
     * simply move the failure to commit time, as an
     * `UnexpectedRollbackException` that 500s the report **after** the ambulance
     * has been called. That is ANALYSIS.md finding F1, reintroduced by the very
     * bookkeeping meant to document it.
     *
     * With `REQUIRES_NEW` the delivery row commits or rolls back on its own, so
     * the one honest line per recipient is durable even if the surrounding
     * request later fails.
     *
     * The read-then-save is still one unit, which is what stops two threads
     * recording the same triple from both inserting.
     */
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public AlertDelivery recordAttempt(
            Long accidentId,
            AlertChannel channel,
            String recipient,
            DeliveryOutcome result
    ) {
        if (accidentId == null || channel == null || recipient == null || recipient.isBlank()) {
            log.warn("⚠️ Refusing to record a delivery with a missing key: accident={}, channel={}, recipient={}",
                    accidentId, channel, recipient);
            return null;
        }

        DeliveryOutcome safeResult = result == null ? DeliveryOutcome.failed("No result was supplied.") : result;

        try {
            AlertDelivery delivery = deliveryRepository
                    .findFirstByAccidentIdAndChannelAndRecipient(accidentId, channel, recipient)
                    .orElseGet(() -> AlertDelivery.builder()
                            .accidentId(accidentId)
                            .channel(channel)
                            .recipient(recipient)
                            .build());

            delivery.setOutcome(safeResult.outcome());
            delivery.setDetail(truncate(safeResult.detail()));
            delivery.setAttemptedAt(LocalDateTime.now());

            AlertDelivery saved = deliveryRepository.save(delivery);

            if (safeResult.outcome() == AlertDeliveryOutcome.FAILED) {
                log.warn("⚠️ Delivery FAILED — accident {} | {} → {} | {}",
                        accidentId, channel, recipient, safeResult.detail());
            } else if (safeResult.outcome() == AlertDeliveryOutcome.SKIPPED) {
                log.info("⏭️ Delivery SKIPPED — accident {} | {} → {} | {}",
                        accidentId, channel, recipient, safeResult.detail());
            } else {
                log.info("✅ Delivery SENT — accident {} | {} → {}", accidentId, channel, recipient);
            }

            return saved;

        } catch (DataIntegrityViolationException collision) {
            // Another dispatch inserted this exact (accident, channel, recipient)
            // between the read above and the save. The row that won already says
            // the same thing this one would have, so there is nothing to repair
            // and nothing to report - and, crucially, this transaction is the
            // only one that rolled back.
            log.info("↩️ Delivery for accident {} on {} to {} was recorded concurrently - keeping that row.",
                    accidentId, channel, recipient);
            return null;

        } catch (RuntimeException e) {
            log.error("❌ Could not record delivery for accident {} on {} to {}: {}",
                    accidentId, channel, recipient, e.getMessage());
            return null;
        }
    }

    /**
     * Every delivery recorded for [accidentId], oldest first.
     *
     * Returns an empty list rather than null on failure so a status read cannot
     * fail just because the bookkeeping did - the caller can then honestly say
     * "nothing is recorded", which is different from "the report failed".
     */
    public List<AlertDelivery> deliveriesFor(Long accidentId) {
        if (accidentId == null) {
            return List.of();
        }

        try {
            return deliveryRepository.findByAccidentIdOrderByIdAsc(accidentId);
        } catch (RuntimeException e) {
            log.error("⚠️ Could not read deliveries for accident {}: {}", accidentId, e.getMessage());
            return List.of();
        }
    }

    /** Cuts [detail] to the column width, so a long provider message cannot fail the save. */
    private static String truncate(String detail) {
        if (detail == null || detail.isBlank()) {
            return null;
        }

        String trimmed = detail.trim();
        return trimmed.length() <= MAX_DETAIL_LENGTH
                ? trimmed
                : trimmed.substring(0, MAX_DETAIL_LENGTH);
    }
}
