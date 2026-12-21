package com.campusflow.backend.favorite;
import com.campusflow.backend.favorite.dto.FavoriteResponse;
import com.campusflow.backend.facility.*;
import com.campusflow.backend.user.CampusUser;
import jakarta.persistence.*;
import org.springframework.http.HttpStatus;
import org.springframework.web.server.ResponseStatusException;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.*;
import java.time.ZoneOffset;
import java.util.List;

@Service
@Transactional(readOnly=true)
public class FavoriteService {
    private final FavoriteRepository favorites;
    private final EntityManager em;
    public FavoriteService(FavoriteRepository favorites,EntityManager em) { this.favorites=favorites; this.em=em; }
    public List<FavoriteResponse> list(Long userId) {
        return favorites.findById_UserIdOrderByCreatedAtDesc(userId).stream()
                .filter(f->f.getFacility().isActive()).map(this::response).toList();
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public FavoriteResponse add(Long userId,Long facilityId) {
        // Lock facility then account, consistently with telemetry writers. Serializes duplicate adds.
        Facility f=em.find(Facility.class,facilityId,LockModeType.PESSIMISTIC_WRITE);
        if(f==null || !f.isActive()) throw new FacilityNotFoundException(facilityId);
        CampusUser u=lockUser(userId);
        FavoriteId id=new FavoriteId(userId,facilityId);
        Favorite existing=favorites.findById(id).orElse(null);
        if(existing!=null) return response(existing);
        Favorite created=new Favorite(u,f);
        em.persist(created);
        em.flush();
        return response(created);
    }
    @Transactional(isolation=Isolation.READ_COMMITTED)
    public void remove(Long userId,Long facilityId) {
        lockUser(userId);
        favorites.findById(new FavoriteId(userId,facilityId)).ifPresent(favorites::delete);
    }
    private CampusUser lockUser(Long id) {
        CampusUser user=em.find(CampusUser.class,id,LockModeType.PESSIMISTIC_WRITE);
        if(user==null || !user.isActive()) throw new ResponseStatusException(HttpStatus.FORBIDDEN,"Account disabled");
        return user;
    }
    private FavoriteResponse response(Favorite favorite) {
        Facility f=favorite.getFacility();
        return new FavoriteResponse(f.getId(),f.getName(),f.getType(),f.getAddress(),f.getCapacity(),favorite.getCreatedAt().toInstant(ZoneOffset.UTC));
    }
}
