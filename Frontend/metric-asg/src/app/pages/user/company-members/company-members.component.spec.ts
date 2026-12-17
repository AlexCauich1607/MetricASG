import { of, Subject, throwError } from 'rxjs';
import { Router } from '@angular/router';
import {
  CompanyMember,
  CompanyMembershipStatus,
  CompanyRole,
  UserCompanyMembership
} from '../../../models/company_membership';
import { CompanyContextService } from '../../../services/company-context.service';
import { CompanyMembershipService } from '../../../services/company-membership.service';
import { ComponentFixture, TestBed } from '@angular/core/testing';
import { CompanyMembersComponent } from './company-members.component';
import { HttpErrorResponse } from '@angular/common/http';
import { CompanyInvitationService } from '../../../services/company-invitation.service';
import { CompanyInvitation } from '../../../models/company_invitation';

describe('CompanyMembersComponent', () => {
  let component: CompanyMembersComponent;
  let fixture: ComponentFixture<CompanyMembersComponent>;

  beforeEach(async () => {
    await TestBed.configureTestingModule({
      imports: [CompanyMembersComponent],
      providers: [
        {
          provide: Router,
          useValue: jasmine.createSpyObj('Router', ['navigate'])
        }
      ]
    })
      .compileComponents();

    fixture = TestBed.createComponent(CompanyMembersComponent);
    component = fixture.componentInstance;
    fixture.detectChanges();
  });

  it('should create', () => {
    expect(component).toBeTruthy();
  });

  it('should load members of the selected company', () => {
    const companyContext = TestBed.inject(CompanyContextService);

    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Gerente',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      }
    ];

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValue(of(members));

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);
    expect(component.members()).toEqual(members);
    expect(component.loading()).toBeFalse();
    expect(component.error()).toBeFalse();

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain('Ana');
    expect(content).toContain('ana@example.com');
    expect(fixture.nativeElement.querySelector('app-user-avatar').textContent.trim()).toBe('AL');
  });

  it('should cancel the previous members request when switching companies', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const pendingRequest = new Subject<CompanyMember[]>();

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 18,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:30:00'
    };

    const membersB: CompanyMember[] = [
      {
        membership_id: 20,
        user_id: 12,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Responsable ASG',
        role: CompanyRole.ASG_MANAGER,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.callFake(companyId =>
      companyId === 3
        ? pendingRequest.asObservable()
        : of(membersB)
    );

    companyContext.memberships.set([companyA, companyB]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);
    expect(pendingRequest.observed).toBeTrue();

    // Cambiar de empresa antes de recibir la primera respuesta.
    companyContext.selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // La consulta anterior debe quedar cancelada.
    expect(pendingRequest.observed).toBeFalse();
    expect(getMembersSpy).toHaveBeenCalledWith(7);

    // Únicamente deben conservarse los miembros de Empresa B.
    expect(component.members()).toEqual(membersB);

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain('carlos@example.com');
    expect(content).not.toContain('Empresa A');
  });

  it('should cancel members request when company admin permissions are revoked', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const adminRequest = new Subject<CompanyMember[]>();
    const auditorRequest = new Subject<CompanyMember[]>();

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValues(
      adminRequest.asObservable(),
      auditorRequest.asObservable()
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);
    expect(adminRequest.observed).toBeTrue();

    // Revocar el rol de administrador empresarial.
    companyContext.memberships.set([
      {
        ...membership,
        role: CompanyRole.AUDITOR
      }
    ]);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();


    // Se cancela la solicitud correspondiente al rol anterior.
    expect(adminRequest.observed).toBeFalse();

    // El auditor conserva una solicitud activa de lectura.
    expect(auditorRequest.observed).toBeTrue();

    expect(getMembersSpy).toHaveBeenCalledTimes(2);
    expect(getMembersSpy).toHaveBeenCalledWith(3);

    // Mientras la nueva consulta está pendiente,
    // no deben mostrarse datos de la solicitud anterior.
    expect(component.members()).toEqual([]);
    expect(component.loading()).toBeTrue();
    expect(component.error()).toBeFalse();

    auditorRequest.next([]);
    auditorRequest.complete();

    expect(component.loading()).toBeFalse();

  });

  it('should display an access restriction message when admin permissions are revoked', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Gerente',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      }
    ];

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValue(of(members));

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    let content: string = fixture.nativeElement.textContent;

    expect(content).toContain('ana@example.com');

    // Revocar los permisos de administración.
    companyContext.memberships.set([
      {
        ...membership,
        role: CompanyRole.AUDITOR
      }
    ]);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();


    content = fixture.nativeElement.textContent;

    // El auditor conserva acceso de lectura al directorio.
    expect(content).toContain('ana@example.com');
    expect(component.members()).toEqual(members);

    // No debe aparecer el formulario de invitaciones.
    expect(
      fixture.nativeElement.querySelector('form')
    ).toBeNull();

    // Tampoco deben aparecer acciones de eliminación.
    expect(
      fixture.nativeElement.querySelector(
        'button[aria-label="Eliminar a ana@example.com"]'
      )
    ).toBeNull();

    // El cambio de rol vuelve a consultar los integrantes.
    expect(getMembersSpy).toHaveBeenCalledTimes(2);
    expect(getMembersSpy).toHaveBeenCalledWith(3);

  });

  it('should display an error when company members cannot be loaded', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValue(
      throwError(() => new Error('Network error'))
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);

    expect(component.error()).toBeTrue();
    expect(component.loading()).toBeFalse();
    expect(component.members()).toEqual([]);

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain(
      'No fue posible recuperar los integrantes de la empresa.'
    );
  });

  it('should retry loading company members after an HTTP error', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Gerente',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      }
    ];

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValues(
      throwError(() => new Error('Network error')),
      of(members)
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // La primera consulta falla.
    expect(component.error()).toBeTrue();
    expect(component.members()).toEqual([]);


    const element: HTMLElement = fixture.nativeElement;

    const retryButton: HTMLButtonElement | undefined =
      Array.from(element.querySelectorAll('button'))
        .find(button =>
          button.textContent?.includes('Reintentar')
        );


    expect(retryButton).not.toBeNull();

    // El usuario solicita un nuevo intento.
    retryButton!.click();

    fixture.detectChanges();

    // La segunda consulta se completa correctamente.
    expect(getMembersSpy).toHaveBeenCalledTimes(2);
    expect(getMembersSpy).toHaveBeenCalledWith(3);

    expect(component.error()).toBeFalse();
    expect(component.loading()).toBeFalse();
    expect(component.members()).toEqual(members);

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain('ana@example.com');
    expect(content).not.toContain(
      'No fue posible recuperar los miembros de la empresa.'
    );
  });

  it('should retry only for the currently selected company', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 18,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:30:00'
    };

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValue(of([]));

    companyContext.memberships.set([companyA, companyB]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);

    // Cambiar a Empresa B.
    companyContext.selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledWith(7);

    // Solicitar un reintento sobre la empresa activa.
    component.retryLoadMembers();

    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledTimes(3);

    // Verificar que la última solicitud utiliza Empresa B.
    expect(getMembersSpy.calls.mostRecent().args).toEqual([7]);
  });

  it('should allow retrying members requests with read-only permissions', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const getMembersSpy = spyOn(
      membershipService,
      'getMembers'
    ).and.returnValue(of([]));

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(getMembersSpy).toHaveBeenCalledOnceWith(3);

    // Revocar los permisos administrativos.
    companyContext.memberships.set([
      {
        ...membership,
        role: CompanyRole.AUDITOR
      }
    ]);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // Intentar consultar nuevamente los integrantes.
    component.retryLoadMembers();

    fixture.detectChanges();


    // El auditor conserva permiso de lectura.
    // Primera consulta: administrador.
    // Segunda consulta: cambio de rol.
    // Tercera consulta: reintento manual.
    expect(getMembersSpy).toHaveBeenCalledTimes(3);
    expect(getMembersSpy.calls.mostRecent().args).toEqual([3]);

    expect(component.members()).toEqual([]);

    const element: HTMLElement = fixture.nativeElement;
    const content: string = element.textContent ?? '';

    expect(content).toContain('Integrantes de la empresa');

    // Ya no puede administrar integrantes.
    expect(element.querySelector('form')).toBeNull();

    expect(
      element.querySelector('button[aria-label^="Eliminar a "]')
    ).toBeNull();

  });

  it('should remove a company member after confirmation', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Gerente',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        user_id: 8,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Colaborador',
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of(members));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(of(void 0));

    const confirmSpy = spyOn(window, 'confirm')
      .and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(component.members().length).toBe(2);

    // Eliminar al colaborador.
    component.removeMember(members[1]);

    expect(confirmSpy).toHaveBeenCalled();
    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);

    // La lista debe actualizarse después de la respuesta exitosa.
    expect(component.members().length).toBe(1);
    expect(component.members()[0].membership_id).toBe(10);

    expect(component.removingMemberId()).toBeNull();
    expect(component.removeError()).toBeFalse();
  });

  it('should not remove a company member when confirmation is cancelled', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 18,
        user_id: 8,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Colaborador',
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of(members));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(of(void 0));

    const confirmSpy = spyOn(window, 'confirm')
      .and.returnValue(false);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.removeMember(members[0]);

    expect(confirmSpy).toHaveBeenCalled();
    expect(removeSpy).not.toHaveBeenCalled();

    expect(component.members()).toEqual(members);
    expect(component.removingMemberId()).toBeNull();
    expect(component.removeError()).toBeFalse();
  });

  it('should preserve members when removal fails', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 18,
        user_id: 8,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Colaborador',
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of(members));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(
      throwError(() => new Error('Network error'))
    );

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.removeMember(members[0]);

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);

    // El miembro debe permanecer en la lista.
    expect(component.members()).toEqual(members);

    // Se debe registrar el error de eliminación.
    expect(component.removeError()).toBeTrue();

    // El estado de operación debe liberarse.
    expect(component.removingMemberId()).toBeNull();
  });

  it('should cancel a pending removal when switching companies', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 20,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T11:00:00'
    };

    const memberA: CompanyMember = {
      membership_id: 18,
      user_id: 8,
      name: 'Carlos',
      lastname: 'Pérez',
      email: 'carlos@example.com',
      position: 'Colaborador',
      role: CompanyRole.COLLABORATOR,
      status: CompanyMembershipStatus.ACTIVE,
      joined_at: '2026-11-09T11:00:00'
    };

    const memberB: CompanyMember = {
      ...memberA,
      membership_id: 30,
      user_id: 12,
      name: 'Ana',
      email: 'ana@example.com'
    };

    const pendingRemoval = new Subject<void>();

    spyOn(membershipService, 'getMembers').and.callFake(
      companyId => of(companyId === 3 ? [memberA] : [memberB])
    );

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(pendingRemoval.asObservable());

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([companyA, companyB]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.removeMember(memberA);

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);
    expect(pendingRemoval.observed).toBeTrue();
    expect(component.removingMemberId()).toBe(18);

    // Cambiar de empresa mientras la eliminación está pendiente.
    companyContext.selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // La operación anterior debe quedar cancelada.
    expect(pendingRemoval.observed).toBeFalse();
    expect(component.removingMemberId()).toBeNull();

    // La nueva empresa conserva exclusivamente sus integrantes.
    expect(component.members()).toEqual([memberB]);

    // Una respuesta tardía no debe modificar la lista.
    pendingRemoval.next();
    pendingRemoval.complete();

    expect(component.members()).toEqual([memberB]);
  });

  it('should cancel a pending removal when admin permissions are revoked', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const member: CompanyMember = {
      membership_id: 18,
      user_id: 8,
      name: 'Carlos',
      lastname: 'Pérez',
      email: 'carlos@example.com',
      position: 'Colaborador',
      role: CompanyRole.COLLABORATOR,
      status: CompanyMembershipStatus.ACTIVE,
      joined_at: '2026-11-09T11:00:00'
    };

    const pendingRemoval = new Subject<void>();

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of([member]));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(pendingRemoval.asObservable());

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.removeMember(member);

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);
    expect(pendingRemoval.observed).toBeTrue();
    expect(component.removingMemberId()).toBe(18);

    // Revocar los permisos de administración.
    companyContext.memberships.set([
      {
        ...membership,
        role: CompanyRole.AUDITOR
      }
    ]);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // La operación debe quedar cancelada.
    expect(pendingRemoval.observed).toBeFalse();
    expect(component.removingMemberId()).toBeNull();

    // La lista debe limpiarse y no mostrar integrantes.
    expect(component.members()).toEqual([member]);

    // Una respuesta tardía no debe modificar el estado.
    pendingRemoval.next();
    pendingRemoval.complete();

    expect(component.members()).toEqual([member]);
    expect(removeSpy).toHaveBeenCalledTimes(1);

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain('carlos@example.com');

    expect(
      fixture.nativeElement.querySelector(
        'button[aria-label="Eliminar a carlos@example.com"]'
      )
    ).toBeNull();
  });

  it('should disable removal buttons while a member is being removed', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Gerente',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        user_id: 8,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Colaborador',
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    const pendingRemoval = new Subject<void>();

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of(members));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(pendingRemoval.asObservable());

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    const element: HTMLElement = fixture.nativeElement;

    const buttons = element.querySelectorAll<HTMLButtonElement>(
      'button.members-remove-button'
    );

    expect(buttons.length).toBe(1);
    expect(element.querySelector('button[aria-label="Salir de la empresa"]')).toBeNull();

    buttons[0].click();

    fixture.detectChanges();

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);
    expect(component.removingMemberId()).toBe(18);

    // Todos los botones deben permanecer deshabilitados.
    const updatedButtons =
      element.querySelectorAll<HTMLButtonElement>(
        'button.members-remove-button'
      );

    expect(updatedButtons[0].disabled).toBeTrue();
    expect(updatedButtons[0].querySelector('.spinner-border')).not.toBeNull();

    // Completar la eliminación.
    pendingRemoval.next();
    pendingRemoval.complete();

    fixture.detectChanges();

    expect(component.removingMemberId()).toBeNull();
    expect(component.members().length).toBe(1);
    expect(component.members()[0].membership_id).toBe(10);
  });

  it('should display specific messages for membership removal conflicts', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const member: CompanyMember = {
      membership_id: 18,
      user_id: 8,
      name: 'Carlos',
      lastname: 'Pérez',
      email: 'carlos@example.com',
      position: 'Administrador',
      role: CompanyRole.COMPANY_ADMIN,
      status: CompanyMembershipStatus.ACTIVE,
      joined_at: '2026-11-09T11:00:00'
    };

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of([member]));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    );

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    const scenarios = [
      {
        detail: 'Cannot remove the last active company administrator',
        message: 'No puedes eliminar al último administrador activo'
      },
      {
        detail: 'Cannot remove the last active company member',
        message: 'No puedes eliminar al último integrante activo'
      }
    ];

    for (const scenario of scenarios) {
      removeSpy.and.returnValue(
        throwError(() => new HttpErrorResponse({
          status: 409,
          error: { detail: scenario.detail }
        }))
      );

      component.removeMember(member);
      fixture.detectChanges();

      expect(removeSpy).toHaveBeenCalledWith(3, 18);
      expect(component.removeError()).toBeTrue();
      expect(component.removeErrorMessage())
        .toContain(scenario.message);

      const content: string = fixture.nativeElement.textContent;

      expect(content).toContain(scenario.message);

      // La operación fallida no debe eliminar al integrante.
      expect(component.members()).toEqual([member]);
      expect(component.removingMemberId()).toBeNull();
    }

    expect(removeSpy).toHaveBeenCalledTimes(2);
  });

  it('should update company context after removing own membership', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const router = TestBed.inject(Router);

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 20,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.AUDITOR,
      joined_at: '2026-11-09T11:00:00'
    };

    const currentMember: CompanyMember = {
      membership_id: 10,
      user_id: 5,
      name: 'Ana',
      lastname: 'López',
      email: 'ana@example.com',
      position: 'Administrador',
      role: CompanyRole.COMPANY_ADMIN,
      status: CompanyMembershipStatus.ACTIVE,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of([currentMember, { ...currentMember, membership_id: 11, user_id: 6, name: 'Carlos', email: 'carlos@example.com', user_active: true }]));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(of(void 0));

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([companyA, companyB]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(companyContext.selectedRole())
      .toBe(CompanyRole.COMPANY_ADMIN);

    // La acción propia no debe presentarse como eliminación de otro integrante.
    const leave = fixture.nativeElement.querySelector('button[aria-label="Salir de la empresa"]') as HTMLButtonElement;
    expect(leave).not.toBeNull();
    expect(fixture.nativeElement.querySelector('button[aria-label="Eliminar a ana@example.com"]')).toBeNull();
    expect(fixture.nativeElement.querySelector('button[aria-label="Eliminar a carlos@example.com"]')).not.toBeNull();
    leave.click();

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 10);

    // La membresía eliminada ya no debe existir.
    expect(companyContext.memberships()).toEqual([companyB]);

    // Se selecciona otra empresa disponible.
    expect(companyContext.selectedCompanyId()).toBe(7);

    // Se actualiza el rol de acuerdo con la nueva empresa.
    expect(companyContext.selectedRole())
      .toBe(CompanyRole.AUDITOR);

    // El usuario deja la empresa A y selecciona la empresa B.
    expect(companyContext.selectedCompanyId()).toBe(7);
    expect(companyContext.selectedRole()).toBe(CompanyRole.AUDITOR);

    // La operación de eliminación debe haber terminado.
    expect(component.removingMemberId()).toBeNull();

    // Se mantiene la navegación prevista después de abandonar la empresa.
    expect(router.navigate).toHaveBeenCalledWith(['/user/home']);
  });


  for (const role of [CompanyRole.COLLABORATOR, CompanyRole.ASG_MANAGER, CompanyRole.AUDITOR]) {
    it(`allows ${role} to leave only their own membership`, () => {
      const context = TestBed.inject(CompanyContextService);
      const service = TestBed.inject(CompanyMembershipService);
      const own: UserCompanyMembership = {
        membership_id: 10, company_id: 3, company_name: 'Empresa A', role,
        joined_at: '2026-11-09T10:00:00'
      };
      const member: CompanyMember = {
        membership_id: 10, user_id: 5, name: 'Ana', lastname: 'López',
        email: 'ana@example.com', position: null, role,
        status: CompanyMembershipStatus.ACTIVE, joined_at: own.joined_at
      };
      const other: CompanyMember = { ...member, membership_id: 18, user_id: 8,
        email: 'otro@example.com', role: CompanyRole.COMPANY_ADMIN };
      spyOn(service, 'getMembers').and.returnValue(of([member, other]));
      const remove = spyOn(service, 'removeMember').and.returnValue(of(void 0));
      const confirm = spyOn(window, 'confirm').and.returnValue(false);
      context.memberships.set([own]);
      context.selectCompany(3);
      fixture.detectChanges(); TestBed.flushEffects(); fixture.detectChanges();
      const element: HTMLElement = fixture.nativeElement;
      expect(element.querySelector('button[aria-label^="Eliminar a "]')).toBeNull();
      const leave = element.querySelector<HTMLButtonElement>('button[aria-label="Salir de la empresa"]')!;
      expect(leave).not.toBeNull();
      component.removeMember(other);
      expect(confirm).not.toHaveBeenCalled();
      leave.click();
      expect(confirm).toHaveBeenCalled();
      expect(remove).not.toHaveBeenCalled();
      confirm.and.returnValue(true);
      leave.click();
      expect(remove).toHaveBeenCalledOnceWith(3, 10);
      expect(context.memberships()).toEqual([]);
      expect(context.selectedCompanyId()).toBeNull();
      expect(sessionStorage.getItem('metricasg-selected-company-id')).toBeNull();
      expect(TestBed.inject(Router).navigate).toHaveBeenCalledWith(['/user/home']);
    });
  }

  it('hides own exit for last administrator and supports promoting another active member', () => {
    const context = TestBed.inject(CompanyContextService);
    const svc = TestBed.inject(CompanyMembershipService);
    const own: UserCompanyMembership = { membership_id: 10, company_id: 3, company_name: 'Empresa A', role: CompanyRole.COMPANY_ADMIN, joined_at: '2026-11-09' };
    const self: CompanyMember = { membership_id: 10, user_id: 5, name: 'Ana', lastname: null, email: 'ana@example.com', position: null, role: own.role, status: CompanyMembershipStatus.ACTIVE, user_active: true, joined_at: own.joined_at };
    const other: CompanyMember = { ...self, membership_id: 11, user_id: 6, role: CompanyRole.COLLABORATOR, email: 'other@example.com' };
    spyOn(svc, 'getMembers').and.returnValue(of([self, other]));
    const update = spyOn(svc, 'updateMemberRole').and.returnValue(of(void 0));
    const remove = spyOn(svc, 'removeMember');
    context.memberships.set([own]); context.selectCompany(3);
    fixture.detectChanges(); TestBed.flushEffects(); fixture.detectChanges();
    expect(component.canRemoveMember(self)).toBeFalse();
    component.removeMember(self); expect(remove).not.toHaveBeenCalled();
    expect(component.canChangeRole(self)).toBeFalse();
    expect(component.canChangeRole({ ...other, user_active: false })).toBeFalse();
    component.openRoleModal(other); component.saveRole(); expect(update).not.toHaveBeenCalled();
    component.selectNewRole(CompanyRole.COMPANY_ADMIN); component.saveRole();
    expect(update).toHaveBeenCalledOnceWith(3, 11, CompanyRole.COMPANY_ADMIN);
    expect(component.roleTarget()).toBeNull();
    expect(component.canRemoveMember(self)).toBeTrue();
  });

  it('should not navigate when removing another company member', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const router = TestBed.inject(Router);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const members: CompanyMember[] = [
      {
        membership_id: 10,
        user_id: 5,
        name: 'Ana',
        lastname: 'López',
        email: 'ana@example.com',
        position: 'Administrador',
        role: CompanyRole.COMPANY_ADMIN,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T10:00:00'
      },
      {
        membership_id: 18,
        user_id: 8,
        name: 'Carlos',
        lastname: 'Pérez',
        email: 'carlos@example.com',
        position: 'Colaborador',
        role: CompanyRole.COLLABORATOR,
        status: CompanyMembershipStatus.ACTIVE,
        joined_at: '2026-11-09T11:00:00'
      }
    ];

    spyOn(membershipService, 'getMembers')
      .and.returnValue(of(members));

    const removeSpy = spyOn(
      membershipService,
      'removeMember'
    ).and.returnValue(of(void 0));

    spyOn(window, 'confirm').and.returnValue(true);

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    // Eliminar a otro integrante.
    component.removeMember(members[1]);

    fixture.detectChanges();

    expect(removeSpy).toHaveBeenCalledOnceWith(3, 18);

    // El administrador conserva su empresa y sus permisos.
    expect(companyContext.memberships()).toEqual([membership]);
    expect(companyContext.selectedCompanyId()).toBe(3);
    expect(companyContext.selectedRole())
      .toBe(CompanyRole.COMPANY_ADMIN);

    // La lista se actualiza correctamente.
    expect(component.members()).toEqual([members[0]]);

    // No debe producirse ninguna redirección.
    expect(router.navigate).not.toHaveBeenCalled();
  });

  it('should send an invitation with the selected company role', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const invitation: CompanyInvitation = {
      id: 100,
      company_id: 3,
      invited_by_user_id: 5,
      email: 'nuevo@example.com',
      role: CompanyRole.ASG_MANAGER,
      status: 'PENDING',
      created_at: '2026-11-11T10:00:00Z',
      expires_at: '2026-11-18T10:00:00Z',
      accepted_at: null,
      last_resent_at: null
    };

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    ).and.returnValue(of(invitation));

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set(' nuevo@example.com ');
    component.invitationRole.set(CompanyRole.ASG_MANAGER);

    component.sendInvitation();

    expect(createInvitationSpy).toHaveBeenCalledOnceWith({
      company_id: 3,
      email: 'nuevo@example.com',
      role: CompanyRole.ASG_MANAGER
    });

    expect(component.invitationSuccess()).toBeTrue();
    expect(component.invitationErrorMessage()).toBeNull();
    expect(component.invitationEmail()).toBe('');
    expect(component.invitationRole()).toBe(
      CompanyRole.COLLABORATOR
    );

    fixture.detectChanges();

    const content: string = fixture.nativeElement.textContent;

    expect(content).toContain(
      'La invitación se envió correctamente.'
    );
  });

  it('should prevent duplicate invitation submissions while sending', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const pendingRequest = new Subject<CompanyInvitation>();

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    ).and.returnValue(pendingRequest.asObservable());

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set('nuevo@example.com');
    component.invitationRole.set(CompanyRole.AUDITOR);

    component.sendInvitation();

    expect(component.sendingInvitation()).toBeTrue();
    expect(createInvitationSpy).toHaveBeenCalledTimes(1);

    // Intentar enviar nuevamente mientras la solicitud sigue activa.
    component.sendInvitation();

    expect(createInvitationSpy).toHaveBeenCalledTimes(1);

    fixture.detectChanges();

    const submitButton: HTMLButtonElement =
      fixture.nativeElement.querySelector(
        'button[type="submit"]'
      );

    expect(submitButton.disabled).toBeTrue();
    expect(submitButton.textContent).toContain('Enviando...');

    // Simular la finalización de la solicitud.
    pendingRequest.complete();

    expect(component.sendingInvitation()).toBeFalse();
  });

  it('should prevent non-admin users from sending invitations', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COLLABORATOR,
      joined_at: '2026-11-09T10:00:00'
    };

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set('nuevo@example.com');
    component.invitationRole.set(CompanyRole.ASG_MANAGER);

    component.sendInvitation();

    expect(createInvitationSpy).not.toHaveBeenCalled();
    expect(component.sendingInvitation()).toBeFalse();
    expect(component.invitationSuccess()).toBeFalse();

    const form: HTMLFormElement | null =
      fixture.nativeElement.querySelector('form');

    expect(form).toBeNull();

    const content: string = fixture.nativeElement.textContent;
    expect(content).toContain('Integrantes de la empresa');
  });

  it('should cancel a pending invitation when switching companies', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 20,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T11:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const pendingRequest = new Subject<CompanyInvitation>();

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    ).and.returnValue(pendingRequest.asObservable());

    companyContext.memberships.set([companyA, companyB]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set('nuevo@example.com');
    component.invitationRole.set(CompanyRole.ASG_MANAGER);

    component.sendInvitation();

    expect(createInvitationSpy).toHaveBeenCalledOnceWith({
      company_id: 3,
      email: 'nuevo@example.com',
      role: CompanyRole.ASG_MANAGER
    });

    expect(pendingRequest.observed).toBeTrue();
    expect(component.sendingInvitation()).toBeTrue();

    // Cambiar de empresa antes de recibir la respuesta.
    companyContext.selectedCompanyId.set(7);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    expect(pendingRequest.observed).toBeFalse();
    expect(component.sendingInvitation()).toBeFalse();

    expect(component.invitationEmail()).toBe('');
    expect(component.invitationRole()).toBe(
      CompanyRole.COLLABORATOR
    );
    expect(component.invitationSuccess()).toBeFalse();
    expect(component.invitationErrorMessage()).toBeNull();

    // Una respuesta tardía no debe modificar el nuevo contexto.
    pendingRequest.next({
      id: 100,
      company_id: 3,
      invited_by_user_id: 5,
      email: 'nuevo@example.com',
      role: CompanyRole.ASG_MANAGER,
      status: 'PENDING',
      created_at: '2026-11-11T10:00:00Z',
      expires_at: '2026-11-18T10:00:00Z',
      accepted_at: null,
      last_resent_at: null
    });

    expect(component.invitationSuccess()).toBeFalse();
  });

  it('should handle invitation HTTP errors and allow retrying', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    ).and.returnValues(
      throwError(() => new HttpErrorResponse({
        status: 409,
        error: {
          detail: 'Invitation already pending'
        }
      })),
      of({
        id: 100,
        company_id: 3,
        invited_by_user_id: 5,
        email: 'nuevo@example.com',
        role: CompanyRole.AUDITOR,
        status: 'PENDING' as const,
        created_at: '2026-11-11T10:00:00Z',
        expires_at: '2026-11-18T10:00:00Z',
        accepted_at: null,
        last_resent_at: null
      })
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set('nuevo@example.com');
    component.invitationRole.set(CompanyRole.AUDITOR);

    // Primer intento: error HTTP 409.
    component.sendInvitation();

    expect(component.invitationSuccess()).toBeFalse();
    expect(component.sendingInvitation()).toBeFalse();
    expect(component.invitationErrorMessage()).toContain(
      'existe un conflicto'
    );

    // El formulario debe conservar sus valores.
    expect(component.invitationEmail()).toBe('nuevo@example.com');
    expect(component.invitationRole()).toBe(CompanyRole.AUDITOR);

    fixture.detectChanges();

    expect(fixture.nativeElement.textContent).toContain(
      'existe un conflicto'
    );

    // Segundo intento: respuesta exitosa.
    component.sendInvitation();

    expect(createInvitationSpy).toHaveBeenCalledTimes(2);
    expect(component.invitationSuccess()).toBeTrue();
    expect(component.invitationErrorMessage()).toBeNull();
    expect(component.invitationEmail()).toBe('');
    expect(component.invitationRole()).toBe(
      CompanyRole.COLLABORATOR
    );
  });

  it('should reject invalid invitation email addresses', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    );

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    component.invitationEmail.set('correo-invalido');
    component.invitationRole.set(CompanyRole.COLLABORATOR);

    component.sendInvitation();

    expect(createInvitationSpy).not.toHaveBeenCalled();
    expect(component.sendingInvitation()).toBeFalse();
    expect(component.invitationSuccess()).toBeFalse();
  });

  [
    {
      status: 403,
      expectedMessage:
        'No tienes permisos para enviar invitaciones a esta empresa.'
    },
    {
      status: 404,
      expectedMessage:
        'No se encontró la empresa o el usuario indicado.'
    },
    {
      status: 500,
      expectedMessage:
        'No fue posible enviar la invitación. Inténtalo nuevamente.'
    }
  ].forEach(({ status, expectedMessage }) => {
    it(`should display the correct invitation error for HTTP ${status}`, () => {
      const companyContext = TestBed.inject(CompanyContextService);
      const membershipService = TestBed.inject(CompanyMembershipService);
      const invitationService = TestBed.inject(CompanyInvitationService);

      const membership: UserCompanyMembership = {
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      };

      spyOn(membershipService, 'getMembers').and.returnValue(of([]));

      const createInvitationSpy = spyOn(
        invitationService,
        'createInvitation'
      ).and.returnValue(
        throwError(() => new HttpErrorResponse({ status }))
      );

      companyContext.memberships.set([membership]);
      companyContext.selectedCompanyId.set(3);

      fixture.detectChanges();
      TestBed.flushEffects();
      fixture.detectChanges();

      component.invitationEmail.set('nuevo@example.com');
      component.sendInvitation();

      expect(createInvitationSpy).toHaveBeenCalledOnceWith({
        company_id: 3,
        email: 'nuevo@example.com',
        role: CompanyRole.COLLABORATOR
      });

      expect(component.invitationSuccess()).toBeFalse();
      expect(component.sendingInvitation()).toBeFalse();
      expect(component.invitationErrorMessage()).toBe(expectedMessage);

      fixture.detectChanges();

      const content: string = fixture.nativeElement.textContent;
      expect(content).toContain(expectedMessage);
    });
  });

  it('should submit an invitation using the HTML form', () => {
    const companyContext = TestBed.inject(CompanyContextService);
    const membershipService = TestBed.inject(CompanyMembershipService);
    const invitationService = TestBed.inject(CompanyInvitationService);

    const membership: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    spyOn(membershipService, 'getMembers').and.returnValue(of([]));

    const createInvitationSpy = spyOn(
      invitationService,
      'createInvitation'
    ).and.returnValue(of({
      id: 100,
      company_id: 3,
      invited_by_user_id: 5,
      email: 'nuevo@example.com',
      role: CompanyRole.AUDITOR,
      status: 'PENDING',
      created_at: '2026-11-11T10:00:00Z',
      expires_at: '2026-11-18T10:00:00Z',
      accepted_at: null,
      last_resent_at: null
    }));

    companyContext.memberships.set([membership]);
    companyContext.selectedCompanyId.set(3);

    fixture.detectChanges();
    TestBed.flushEffects();
    fixture.detectChanges();

    const emailInput: HTMLInputElement =
      fixture.nativeElement.querySelector('#invitationEmail');

    const roleSelect: HTMLSelectElement =
      fixture.nativeElement.querySelector('#invitationRole');

    const form: HTMLFormElement =
      fixture.nativeElement.querySelector('form');

    expect(emailInput).not.toBeNull();
    expect(roleSelect).not.toBeNull();
    expect(form).not.toBeNull();

    emailInput.value = 'nuevo@example.com';
    emailInput.dispatchEvent(new Event('input'));

    roleSelect.value = CompanyRole.AUDITOR;
    roleSelect.dispatchEvent(new Event('change'));

    fixture.detectChanges();

    expect(component.invitationEmail()).toBe('nuevo@example.com');
    expect(component.invitationRole()).toBe(CompanyRole.AUDITOR);

    form.dispatchEvent(
      new Event('submit', {
        bubbles: true,
        cancelable: true
      })
    );

    expect(createInvitationSpy).toHaveBeenCalledOnceWith({
      company_id: 3,
      email: 'nuevo@example.com',
      role: CompanyRole.AUDITOR
    });

    expect(component.invitationSuccess()).toBeTrue();

    fixture.detectChanges();

    expect(fixture.nativeElement.textContent).toContain(
      'La invitación se envió correctamente.'
    );
  });

  describe('immediate company context protection', () => {

    const companyA: UserCompanyMembership = {
      membership_id: 10,
      company_id: 3,
      company_name: 'Empresa A',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const companyB: UserCompanyMembership = {
      membership_id: 20,
      company_id: 7,
      company_name: 'Empresa B',
      role: CompanyRole.COMPANY_ADMIN,
      joined_at: '2026-11-09T10:00:00'
    };

    const memberA: CompanyMember = {
      membership_id: 15,
      user_id: 5,
      name: 'Ana',
      lastname: 'López',
      email: 'ana@example.com',
      position: 'Gerente',
      role: CompanyRole.COLLABORATOR,
      status: CompanyMembershipStatus.ACTIVE,
      joined_at: '2026-11-09T10:00:00'
    };

    const memberB: CompanyMember = {
      ...memberA,
      membership_id: 25,
      user_id: 8,
      name: 'Carlos',
      lastname: 'García',
      email: 'carlos@example.com'
    };


    let companyContext: CompanyContextService;

    let membershipService: CompanyMembershipService;

    let invitationService: CompanyInvitationService;


    function synchronize(): void {

      fixture.detectChanges();

      TestBed.flushEffects();

      fixture.detectChanges();

    }


    beforeEach(() => {

      companyContext =
        TestBed.inject(CompanyContextService);

      membershipService =
        TestBed.inject(CompanyMembershipService);

      invitationService =
        TestBed.inject(CompanyInvitationService);


      spyOn(
        membershipService,
        'getMembers'
      ).and.callFake(companyId =>

        of(
          companyId === 3
            ? [memberA]
            : [memberB]
        )

      );


      companyContext.memberships.set([
        companyA,
        companyB
      ]);

      companyContext.selectedCompanyId.set(3);

      synchronize();

    });


    it('should immediately hide members from the previous company', () => {

      expect(component.members())
        .toEqual([memberA]);

      companyContext.selectedCompanyId.set(7);

      // Sin sincronizar los efectos reactivos.

      expect(component.members())
        .toEqual([]);

      expect(component.hasCurrentContext())
        .toBeFalse();

      expect(component.loading())
        .toBeTrue();

      expect(component.error())
        .toBeFalse();

      synchronize();

      expect(component.members())
        .toEqual([memberB]);

      expect(component.hasCurrentContext())
        .toBeTrue();

      expect(component.loading())
        .toBeFalse();

    });


    it('should block removal using the previous company context', () => {

      const removeSpy = spyOn(
        membershipService,
        'removeMember'
      ).and.returnValue(of(void 0));

      const confirmSpy = spyOn(
        window,
        'confirm'
      ).and.returnValue(true);


      companyContext.selectedCompanyId.set(7);

      component.removeMember(memberA);


      expect(confirmSpy)
        .not.toHaveBeenCalled();

      expect(removeSpy)
        .not.toHaveBeenCalled();

    });


    it('should block invitations using the previous company form', () => {

      const invitationSpy = spyOn(
        invitationService,
        'createInvitation'
      );

      component.invitationEmail.set(
        'nuevo@example.com'
      );

      component.invitationRole.set(
        CompanyRole.ASG_MANAGER
      );


      companyContext.selectedCompanyId.set(7);

      component.sendInvitation();


      expect(invitationSpy)
        .not.toHaveBeenCalled();

      synchronize();

      expect(component.invitationEmail())
        .toBe('');

      expect(component.invitationRole())
        .toBe(CompanyRole.COLLABORATOR);

    });


    it('should invalidate the directory immediately when the role changes', () => {

      companyContext.memberships.set([

        {
          ...companyA,
          role: CompanyRole.AUDITOR
        },

        companyB

      ]);


      expect(component.hasCurrentContext())
        .toBeFalse();

      expect(component.members())
        .toEqual([]);

      expect(component.loading())
        .toBeTrue();


      synchronize();


      expect(component.hasCurrentContext())
        .toBeTrue();

      expect(component.members())
        .toEqual([memberA]);

      expect(companyContext.selectedRole())
        .toBe(CompanyRole.AUDITOR);

    });


    it('should ignore removal responses after an immediate company change', () => {

      const pendingRemoval =
        new Subject<void>();

      spyOn(
        membershipService,
        'removeMember'
      ).and.returnValue(
        pendingRemoval.asObservable()
      );

      spyOn(
        window,
        'confirm'
      ).and.returnValue(true);


      component.removeMember(memberA);

      expect(pendingRemoval.observed)
        .toBeTrue();


      companyContext.selectedCompanyId.set(7);

      pendingRemoval.error(
        new HttpErrorResponse({
          status: 500
        })
      );


      expect(component.removeError())
        .toBeFalse();

      expect(component.removeErrorMessage())
        .toBeNull();


      synchronize();


      expect(component.members())
        .toEqual([memberB]);

    });


    it('should ignore invitation errors from the previous company', () => {

      const pendingInvitation =
        new Subject<CompanyInvitation>();

      spyOn(
        invitationService,
        'createInvitation'
      ).and.returnValue(
        pendingInvitation.asObservable()
      );


      component.invitationEmail.set(
        'nuevo@example.com'
      );

      component.sendInvitation();

      expect(pendingInvitation.observed)
        .toBeTrue();


      companyContext.selectedCompanyId.set(7);

      pendingInvitation.error(
        new HttpErrorResponse({
          status: 409
        })
      );


      expect(component.invitationErrorMessage())
        .toBeNull();

      expect(component.invitationSuccess())
        .toBeFalse();


      synchronize();


      expect(component.invitationEmail())
        .toBe('');

      expect(component.members())
        .toEqual([memberB]);

    });

  });

  describe('T04 invitations modal', () => {

    it('preserves inline invitation form, uses secondary button, and manages invitations inside a modal', () => {
      const companyContext = TestBed.inject(CompanyContextService);
      const membershipService = TestBed.inject(CompanyMembershipService);
      const invitationService = TestBed.inject(CompanyInvitationService);

      spyOn(membershipService, 'getMembers').and.returnValue(of([]));
      const listSpy = spyOn(invitationService, 'listCompanyInvitations').and.returnValue(of({
        total: 2,
        limit: 10,
        offset: 0,
        invitations: [
          {
            id: 101,
            company_id: 3,
            invited_by_user_id: 1,
            email: 'pendiente@example.com',
            role: CompanyRole.COLLABORATOR,
            status: 'PENDING',
            created_at: '2026-12-01T10:00:00Z',
            expires_at: '2026-12-08T10:00:00Z',
            accepted_at: null,
            last_resent_at: null,
            delivery_status: 'SENT'
          },
          {
            id: 102,
            company_id: 3,
            invited_by_user_id: 1,
            email: 'aceptada@example.com',
            role: CompanyRole.AUDITOR,
            status: 'ACCEPTED',
            created_at: '2026-11-28T09:00:00Z',
            expires_at: '2026-12-05T09:00:00Z',
            accepted_at: '2026-11-29T09:00:00Z',
            last_resent_at: null,
            delivery_status: 'SENT'
          }
        ]
      }));

      companyContext.memberships.set([{
        membership_id: 10,
        company_id: 3,
        company_name: 'Empresa A',
        role: CompanyRole.COMPANY_ADMIN,
        joined_at: '2026-11-09T10:00:00'
      }]);
      companyContext.selectedCompanyId.set(3);

      fixture.detectChanges();
      TestBed.flushEffects();
      fixture.detectChanges();

      const el = fixture.nativeElement as HTMLElement;
      expect(el.querySelector('#invitationEmail')).toBeTruthy();
      expect(el.querySelector('#invitationRole')).toBeTruthy();

      const invitationHeader = el.querySelector('.members-invitation__header') as HTMLElement;
      expect(invitationHeader).toBeTruthy();
      expect(invitationHeader.querySelector('#members-invitation-title')).toBeTruthy();

      const manageBtn = invitationHeader.querySelector('.members-manage-invitations-btn') as HTMLButtonElement;
      expect(manageBtn).toBeTruthy();
      expect(manageBtn.classList.contains('asg-btn--secondary')).toBeTrue();
      expect(el.querySelector('.members-invitations-modal')).toBeNull();

      manageBtn.click();
      fixture.detectChanges();

      expect(listSpy).toHaveBeenCalledWith(3, { limit: 10, offset: 0 });
      const modal = el.querySelector('.members-invitations-modal') as HTMLElement;
      expect(modal).toBeTruthy();
      expect(el.querySelectorAll('.members-invitations-modal').length).toBe(1);
      expect(modal.getAttribute('role')).toBe('dialog');
      expect(modal.getAttribute('aria-modal')).toBe('true');
      expect(modal.querySelectorAll('.btn-close').length).toBe(1);
      expect(modal.querySelector('.modal-footer')).toBeNull();
      expect(modal.querySelector('.members-inv-history')?.textContent).toContain('2 invitaciones');
      expect(modal.querySelectorAll('.members-status__dot').length).toBe(2);
      expect(modal.textContent).toContain('Gestionar invitaciones');
      expect(modal.textContent).toContain('pendiente@example.com');
      expect(modal.textContent).toContain('aceptada@example.com');

      const rows = modal.querySelectorAll('tbody tr');
      expect(rows.length).toBe(2);
      expect(rows[0].textContent).toContain('Reenviar');
      expect(rows[0].textContent).toContain('Revocar');
      expect(rows[1].textContent).not.toContain('Reenviar');
      expect(rows[1].textContent).toContain('—');

      const filterSelect = modal.querySelector('#inv-status-filter') as HTMLSelectElement;
      filterSelect.value = 'PENDING';
      filterSelect.dispatchEvent(new Event('change'));
      fixture.detectChanges();
      expect(listSpy).toHaveBeenCalledWith(3, { limit: 10, offset: 0, status: 'PENDING' });

      const search = modal.querySelector('#inv-email-search') as HTMLInputElement;
      search.value = '  ejemplo  ';
      jasmine.clock().install();
      try {
        search.dispatchEvent(new Event('input'));
        jasmine.clock().tick(300);
      } finally {
        jasmine.clock().uninstall();
      }
      fixture.detectChanges();
      expect(listSpy).toHaveBeenCalledWith(3, { limit: 10, offset: 0, status: 'PENDING', search: 'ejemplo' });
      expect(component.invitationsPage()).toBe(1);

      const closeBtn = modal.querySelector('.btn-close') as HTMLButtonElement;
      closeBtn.click();
      fixture.detectChanges();
      expect(el.querySelector('.members-invitations-modal')).toBeNull();
    });

  });

});
