package com.campusflow.backend.notification;
import com.campusflow.backend.facility.Facility;
import com.campusflow.backend.user.CampusUser;
import com.campusflow.backend.notification.dto.NotificationPreferencesRequest;
import jakarta.persistence.*;
import org.springframework.data.domain.PageRequest;
import org.springframework.http.HttpStatus;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import org.springframework.web.server.ResponseStatusException;
import java.time.*;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class NotificationService {
    private final NotificationRepository notifications;
    private final NotificationPreferenceRepository preferences;
    private final EntityManager em;
    public NotificationService(NotificationRepository notifications,NotificationPreferenceRepository preferences,EntityManager em){
        this.notifications=notifications;this.preferences=preferences;this.em=em;
    }
    public record Preferences(boolean enabled,boolean crowdAlertsEnabled,boolean availabilityAlertsEnabled,int crowdThresholdPercent) {}
    public record Entry(Long id,Long facilityId,String notificationType,String title,String message,Instant createdAt,Instant readAt) {}
    public record Inbox(List<Entry> content,int page,int size,long totalElements,int totalPages,long unreadCount) {}
    public Inbox list(Long id,int page,int size){
        if(page<0||page>1000000||size<1||size>100) throw new IllegalArgumentException("Invalid page or size");
        var result=notifications.findByUser_IdOrderByCreatedAtDescIdDesc(id,PageRequest.of(page,size));
        return new Inbox(result.getContent().stream().map(this::entry).toList(),page,size,result.getTotalElements(),result.getTotalPages(),notifications.countByUser_IdAndReadAtIsNull(id));
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Entry read(Long userId,Long notificationId){
        Notification n=em.find(Notification.class,notificationId,LockModeType.PESSIMISTIC_WRITE);
        if(n==null||!n.getUser().getId().equals(userId)) throw new ResponseStatusException(HttpStatus.NOT_FOUND,"Notification not found");
        n.markRead(); return entry(n);
    }
    public Preferences preferences(Long userId){return preferences.findById(userId).map(this::view).orElse(defaults());}
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public Preferences update(Long userId,NotificationPreferencesRequest request){
        CampusUser user=em.find(CampusUser.class,userId,LockModeType.PESSIMISTIC_WRITE);
        if(user==null||!user.isActive()) throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Account disabled");
        NotificationPreference p=preferences.findById(userId).orElse(null);
        if(p==null){p=new NotificationPreference(user);em.persist(p);}
        p.update(request.enabled(),request.crowdAlertsEnabled(),request.availabilityAlertsEnabled(),request.crowdThresholdPercent());
        return view(p);
    }
    // Called only for a newly applied LIVE reading, inside the occupancy transaction.
    @Transactional(propagation=Propagation.MANDATORY)
    public void occupancyChanged(Facility facility,Integer previous,int current){
        if(previous==null||previous==current)return;
        int capacity=facility.getCapacity();
        var users=em.createQuery("select f.user from Favorite f where f.facility.id=:id and f.user.active=true order by f.user.id",CampusUser.class)
                .setParameter("id",facility.getId()).getResultList();
        for(CampusUser user:users){
            Preferences p=preferences(user.getId());
            if(!p.enabled())continue;
            long limit=(long)p.crowdThresholdPercent()*capacity;
            if(p.crowdAlertsEnabled()&&100L*previous<limit&&100L*current>=limit)
                notifications.save(new Notification(user,facility,"CROWD_THRESHOLD","Crowd alert",facility.getName()+" reached your crowd threshold."));
            if(p.availabilityAlertsEnabled()&&previous>=capacity&&current<capacity)
                notifications.save(new Notification(user,facility,"AVAILABILITY","Places available",facility.getName()+" has available places again."));
        }
    }
    private Preferences defaults(){return new Preferences(true,true,true,80);}
    private Preferences view(NotificationPreference p){return new Preferences(p.isEnabled(),p.isCrowdAlertsEnabled(),p.isAvailabilityAlertsEnabled(),p.getCrowdThresholdPercent());}
    private Entry entry(Notification n){return new Entry(n.getId(),n.getFacility()==null?null:n.getFacility().getId(),n.getNotificationType(),n.getTitle(),n.getMessage(),instant(n.getCreatedAt()),instant(n.getReadAt()));}
    private static Instant instant(LocalDateTime t){return t==null?null:t.toInstant(ZoneOffset.UTC);}
}
