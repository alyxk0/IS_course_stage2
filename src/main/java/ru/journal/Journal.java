package ru.journal;

import java.util.*;
import java.math.BigDecimal;
import java.sql.SQLException;
import org.springframework.boot.*;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.context.annotation.*;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.security.config.annotation.web.builders.HttpSecurity;
import org.springframework.security.core.Authentication;
import org.springframework.security.core.userdetails.User;
import org.springframework.security.oauth2.core.oidc.user.OidcUser;
import org.springframework.security.provisioning.InMemoryUserDetailsManager;
import org.springframework.security.web.SecurityFilterChain;
import org.springframework.security.web.csrf.CsrfToken;
import org.springframework.web.bind.annotation.*;
import org.springframework.http.*;
import org.springframework.dao.DataAccessException;
import org.springframework.web.server.ResponseStatusException;

@SpringBootApplication
@RestController
public class Journal {
    public static void main(String[] args) { SpringApplication.run(Journal.class,args); }

    private final JdbcTemplate db;
    public Journal(JdbcTemplate db) { this.db=db; }

    @Bean @Profile("demo")
    InMemoryUserDetailsManager users() {
        var users=new InMemoryUserDetailsManager();
        for(String name:List.of("admin","lecturer","practice-a","practice-b","student-a","student-b","student-c","outsider"))
            users.createUser(User.withUsername("demo-"+name).password("{noop}journal").roles("DEMO").build());
        return users;
    }

    @Bean
    SecurityFilterChain security(HttpSecurity http, org.springframework.core.env.Environment env) throws Exception {
        http.authorizeHttpRequests(a->a.anyRequest().authenticated());
        if(env.matchesProfiles("lms")) http.oauth2Login(o->{});
        else http.formLogin(f->{});
        return http.build();
    }

    long actor(Authentication auth) {
        String subject=auth.getPrincipal() instanceof OidcUser user ? user.getSubject() : auth.getName();
        Long id=db.queryForObject("select journal.account_id(?)",Long.class,subject);
        if(id==null) throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        return id;
    }

    @GetMapping("/api/me")
    Map<String,Object> me(Authentication auth,CsrfToken csrf) {
        long id=actor(auth);
        var me=db.queryForMap("select full_name,is_admin from journal.account where id=?",id);
        me.put("csrf",csrf.getToken());
        me.put("journals",db.queryForList("select * from journal.available_journals(?)",id));
        if(Boolean.TRUE.equals(me.get("is_admin"))) {
            for(String table:List.of("account","term","stream","discipline","offering","study_group","lab_work","enrollment","lecturer_assignment","practitioner_assignment"))
                me.put(table,db.queryForList("select * from journal."+table+" order by 1,2"));
        }
        return me;
    }

    @GetMapping("/api/rows")
    List<Map<String,Object>> rows(Authentication auth,@RequestParam long offering) {
        return db.queryForList("select * from journal.journal_rows(?,?)",actor(auth),offering);
    }

    @GetMapping("/api/history")
    List<Map<String,Object>> history(Authentication auth,@RequestParam long offering,@RequestParam long group,
            @RequestParam long student,@RequestParam int lab) {
        return db.queryForList("select h.*,a.full_name from journal.grade_changes(?,?,?,?,?) h join journal.account a on a.id=h.author_id order by h.version desc",
            actor(auth),offering,group,student,lab);
    }

    record Grade(long offering,long group,long student,int lab,BigDecimal points,String comment,int version) {}
    @PostMapping("/api/grade")
    void save(Authentication auth,@RequestBody Grade g) {
        db.update("call journal.set_grade(?,?,?,?,?,?,?,?)",actor(auth),g.offering,g.group,g.student,g.lab,g.points,g.comment,g.version);
    }

    record Setting(String kind,int first,int second,int third,String title,BigDecimal limit) {}
    @PostMapping("/api/settings")
    void settings(Authentication auth,@RequestBody Setting s) {
        long id=actor(auth);
        if(!Boolean.TRUE.equals(db.queryForObject("select is_admin from journal.account where id=?",Boolean.class,id)))
            throw new ResponseStatusException(HttpStatus.FORBIDDEN);
        long a=s.first,b=s.second,c=s.third;
        switch(s.kind) {
            case "term" -> db.update("insert into journal.term(academic_year,semester) values (?,?)",a,b);
            case "discipline" -> db.update("insert into journal.discipline(code,title) values (?,?)",s.title.split(" ",2)[0],s.title.substring(s.title.indexOf(' ')+1));
            case "stream","study_group" -> db.update("insert into journal."+s.kind+"("+(s.kind.equals("stream")?"term_id":"stream_id")+",code) values (?,?)",a,s.title);
            case "offering" -> db.update("insert into journal.offering(discipline_id,stream_id) values (?,?)",a,b);
            case "enrollment" -> db.update("insert into journal.enrollment values (?,?)",a,b);
            case "lab" -> db.update("call journal.configure_lab(?,?,?,?,?)",id,a,s.second,s.title,s.limit);
            case "lecturer" -> db.update("call journal.assign_lecturer(?,?,?)",id,a,b);
            case "practice" -> db.update("call journal.configure_group_journal(?,?,?,?)",id,a,b,c);
            default -> throw new ResponseStatusException(HttpStatus.BAD_REQUEST);
        }
    }

    @ExceptionHandler(DataAccessException.class)
    ResponseEntity<String> failure(DataAccessException e) {
        String state=e.getMostSpecificCause() instanceof SQLException sql ? sql.getSQLState() : "";
        return switch(String.valueOf(state)) {
            case "40001","23505" -> ResponseEntity.status(409).body("Запись уже существует или изменилась. Откройте её заново.");
            case "42501" -> ResponseEntity.status(403).body("Нет доступа к этому журналу");
            default -> ResponseEntity.badRequest().body("Проверьте диапазон баллов и связь группы с дисциплиной.");
        };
    }
}
