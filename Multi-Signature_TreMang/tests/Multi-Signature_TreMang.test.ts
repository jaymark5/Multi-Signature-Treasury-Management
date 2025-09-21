import { describe, it, beforeEach, expect } from 'vitest';
import { Cl } from '@stacks/transactions';

const accounts = simnet.getAccounts();
const address1 = accounts.get('wallet_1')!;
const address2 = accounts.get('wallet_2')!;
const address3 = accounts.get('wallet_3')!;
const address4 = accounts.get('wallet_4')!;
const deployer = accounts.get('deployer')!;

const contractName = 'multisig-treasury';

describe('Multi-Signature Treasury Contract', () => {
  beforeEach(() => {
    simnet.deployContract(contractName, Cl.contractPrincipal(deployer, contractName), deployer);
  });

  describe('Initial State', () => {
    it('should initialize with deployer as first signer', () => {
      const result = simnet.callReadOnlyFn(
        contractName,
        'is-authorized-signer',
        [Cl.principal(deployer)],
        deployer
      );
      expect(result.result).toEqual(Cl.bool(true));
    });

    it('should have initial threshold of 2', () => {
      const result = simnet.callReadOnlyFn(
        contractName,
        'get-signature-threshold',
        [],
        deployer
      );
      expect(result.result).toEqual(Cl.uint(2));
    });

    it('should have 1 total signer initially', () => {
      const result = simnet.callReadOnlyFn(
        contractName,
        'get-total-signers',
        [],
        deployer
      );
      expect(result.result).toEqual(Cl.uint(1));
    });

    it('should have zero treasury balance initially', () => {
      const result = simnet.callReadOnlyFn(
        contractName,
        'get-treasury-balance',
        [],
        deployer
      );
      expect(result.result).toEqual(Cl.uint(0));
    });
  });

  describe('Signer Management', () => {
    it('should allow authorized signer to propose adding new signer', () => {
      const result = simnet.callPublicFn(
        contractName,
        'add-signer',
        [Cl.principal(address1)],
        deployer
      );
      expect(result.result).toBeOk(Cl.uint(1));
    });

    it('should not allow unauthorized user to add signer', () => {
      const result = simnet.callPublicFn(
        contractName,
        'add-signer',
        [Cl.principal(address2)],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(100)); // ERR_NOT_AUTHORIZED
    });

    it('should not allow adding existing signer', () => {
      const result = simnet.callPublicFn(
        contractName,
        'add-signer',
        [Cl.principal(deployer)],
        deployer
      );
      expect(result.result).toBeErr(Cl.uint(102)); // ERR_ALREADY_SIGNER
    });

    it('should create proposal with correct details', () => {
      // Propose adding address1
      simnet.callPublicFn(
        contractName,
        'add-signer',
        [Cl.principal(address1)],
        deployer
      );

      // Check proposal details
      const proposal = simnet.callReadOnlyFn(
        contractName,
        'get-proposal',
        [Cl.uint(1)],
        deployer
      );

      expect(proposal.result).toBeSome();
      const proposalData = proposal.result.value.data;
      expect(proposalData.proposer).toEqual(Cl.principal(deployer));
      expect(proposalData['proposal-type']).toEqual(Cl.stringAscii('add-signer'));
      expect(proposalData.approvals).toEqual(Cl.uint(1));
    });
  });

  describe('Voting System', () => {
    beforeEach(() => {
      // Add second signer first
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(1), Cl.bool(true)], address1);
      simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
    });

    it('should allow authorized signer to vote on proposal', () => {
      // Create new proposal
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address2)], deployer);
      
      // Vote on it
      const result = simnet.callPublicFn(
        contractName,
        'vote-proposal',
        [Cl.uint(2), Cl.bool(true)],
        address1
      );
      expect(result.result).toBeOk(Cl.bool(true));
    });

    it('should not allow voting twice on same proposal', () => {
      // Create new proposal
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address2)], deployer);
      
      // Vote twice
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(2), Cl.bool(true)], address1);
      const result = simnet.callPublicFn(
        contractName,
        'vote-proposal',
        [Cl.uint(2), Cl.bool(false)],
        address1
      );
      expect(result.result).toBeErr(Cl.uint(105)); // ERR_ALREADY_VOTED
    });

    it('should update vote counts correctly', () => {
      // Create new proposal
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address2)], deployer);
      
      // Vote approve
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(2), Cl.bool(true)], address1);
      
      // Check updated counts
      const proposal = simnet.callReadOnlyFn(contractName, 'get-proposal', [Cl.uint(2)], deployer);
      const proposalData = proposal.result.value.data;
      expect(proposalData.approvals).toEqual(Cl.uint(2)); // deployer + address1
    });
  });

  describe('Treasury Operations', () => {
    beforeEach(() => {
      // Set up multiple signers
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(1), Cl.bool(true)], address1);
      simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
      
      // Deposit funds
      simnet.callPublicFn(contractName, 'deposit', [Cl.uint(1000000)], deployer);
    });

    it('should allow depositing funds', () => {
      const balance = simnet.callReadOnlyFn(contractName, 'get-treasury-balance', [], deployer);
      expect(balance.result).toEqual(Cl.uint(1000000));
    });

    it('should allow proposing transfers', () => {
      const result = simnet.callPublicFn(
        contractName,
        'propose-transfer',
        [Cl.principal(address2), Cl.uint(100000), Cl.stringAscii('Test payment')],
        deployer
      );
      expect(result.result).toBeOk(Cl.uint(2));
    });

    it('should not allow zero amount transfers', () => {
      const result = simnet.callPublicFn(
        contractName,
        'propose-transfer',
        [Cl.principal(address2), Cl.uint(0), Cl.stringAscii('Invalid payment')],
        deployer
      );
      expect(result.result).toBeErr(Cl.uint(111)); // ERR_INVALID_AMOUNT
    });

    it('should execute transfer when threshold met', () => {
      // Propose transfer
      simnet.callPublicFn(
        contractName,
        'propose-transfer',
        [Cl.principal(address2), Cl.uint(100000), Cl.stringAscii('Test payment')],
        deployer
      );
      
      // Get second approval
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(2), Cl.bool(true)], address1);
      
      // Execute
      const result = simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(2)], deployer);
      expect(result.result).toBeOk();
      
      // Check balance decreased
      const balance = simnet.callReadOnlyFn(contractName, 'get-treasury-balance', [], deployer);
      expect(balance.result).toEqual(Cl.uint(900000));
    });
  });

  describe('Time Management', () => {
    it('should allow advancing time', () => {
      const result = simnet.callPublicFn(contractName, 'advance-time', [], deployer);
      expect(result.result).toBeOk(Cl.uint(1));
    });

    it('should track current block correctly', () => {
      simnet.callPublicFn(contractName, 'advance-time', [], deployer);
      simnet.callPublicFn(contractName, 'advance-time', [], deployer);
      
      const block = simnet.callReadOnlyFn(contractName, 'get-current-block', [], deployer);
      expect(block.result).toEqual(Cl.uint(2));
    });

    it('should check proposal status correctly', () => {
      // Create proposal
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      
      // Check status
      const status = simnet.callReadOnlyFn(
        contractName,
        'check-proposal-status',
        [Cl.uint(1)],
        deployer
      );
      
      expect(status.result).toBeTuple({
        'proposal-exists': Cl.bool(true),
        'active': Cl.bool(true),
        'current-time': Cl.uint(0),
        'expires-at': Cl.uint(100),
        'executed': Cl.bool(false),
        'approvals': Cl.uint(1),
        'needs-approvals': Cl.uint(2)
      });
    });
  });

  describe('Threshold Management', () => {
    beforeEach(() => {
      // Add multiple signers
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(1), Cl.bool(true)], address1);
      simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
    });

    it('should allow changing threshold', () => {
      const result = simnet.callPublicFn(
        contractName,
        'change-threshold',
        [Cl.uint(1)],
        deployer
      );
      expect(result.result).toBeOk(Cl.uint(2));
    });

    it('should execute threshold change when approved', () => {
      // Propose threshold change
      simnet.callPublicFn(contractName, 'change-threshold', [Cl.uint(1)], deployer);
      
      // Vote and execute
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(2), Cl.bool(true)], address1);
      simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(2)], deployer);
      
      // Check new threshold
      const threshold = simnet.callReadOnlyFn(contractName, 'get-signature-threshold', [], deployer);
      expect(threshold.result).toEqual(Cl.uint(1));
    });

    it('should not allow invalid threshold', () => {
      const result = simnet.callPublicFn(
        contractName,
        'change-threshold',
        [Cl.uint(0)],
        deployer
      );
      expect(result.result).toBeErr(Cl.uint(110)); // ERR_INVALID_THRESHOLD
    });
  });

  describe('Edge Cases', () => {
    it('should handle non-existent proposal', () => {
      const result = simnet.callPublicFn(
        contractName,
        'vote-proposal',
        [Cl.uint(999), Cl.bool(true)],
        deployer
      );
      expect(result.result).toBeErr(Cl.uint(104)); // ERR_PROPOSAL_NOT_FOUND
    });

    it('should prevent executing proposal without enough approvals', () => {
      // Create proposal but don't get enough votes
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      
      const result = simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
      expect(result.result).toBeErr(Cl.uint(108)); // ERR_INSUFFICIENT_APPROVALS
    });

    it('should prevent double execution', () => {
      // Set up and execute proposal
      simnet.callPublicFn(contractName, 'add-signer', [Cl.principal(address1)], deployer);
      simnet.callPublicFn(contractName, 'vote-proposal', [Cl.uint(1), Cl.bool(true)], address1);
      simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
      
      // Try to execute again
      const result = simnet.callPublicFn(contractName, 'execute-proposal', [Cl.uint(1)], deployer);
      expect(result.result).toBeErr(Cl.uint(107)); // ERR_PROPOSAL_ALREADY_EXECUTED
    });
  });
});