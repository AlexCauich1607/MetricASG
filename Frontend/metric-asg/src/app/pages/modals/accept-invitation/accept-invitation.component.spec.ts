import { of, Subject } from 'rxjs';
import { MatDialogRef } from '@angular/material/dialog';
import { AcceptInvitationComponent } from './accept-invitation.component';
import { CompanyInvitationService } from '../../../services/company-invitation.service';
import { CompanyContextService } from '../../../services/company-context.service';

describe('AcceptInvitationComponent', () => {
  it('accepts once and retries only membership synchronization', () => {
    const request = new Subject<unknown>();
    const invitations = jasmine.createSpyObj<CompanyInvitationService>('invitations', ['acceptInvitation']);
    invitations.acceptInvitation.and.returnValue(request);
    const context = { selectedCompanyId: () => 7, error: () => true,
      refreshMemberships: jasmine.createSpy('refreshMemberships').and.returnValue(of([])) };
    const dialog = jasmine.createSpyObj<MatDialogRef<AcceptInvitationComponent>>('dialog', ['close']);
    const component = new AcceptInvitationComponent(dialog, invitations, context as unknown as CompanyContextService);
    component.token = ' token ';
    component.submit();
    component.submit();
    expect(invitations.acceptInvitation).toHaveBeenCalledOnceWith({ token: 'token' });
    request.next({});
    request.complete();
    expect(component.accepted).toBeTrue();
    component.submit();
    expect(invitations.acceptInvitation).toHaveBeenCalledTimes(1);
    expect(context.refreshMemberships).toHaveBeenCalledTimes(2);
    expect(context.refreshMemberships).toHaveBeenCalledWith(7);
  });
});
