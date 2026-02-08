// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ERC721} from "@openzeppelin/contracts/token/ERC721/ERC721.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {IERC721Receiver} from "@openzeppelin/contracts/token/ERC721/IERC721Receiver.sol";

contract Ticket is ERC721, Ownable, IERC721Receiver {
    uint256 public immutable maxSupply;
    uint256 public immutable price;
    IERC20 public immutable paymentToken;
    string private _baseTokenURI;
    uint256 private _nextTokenId = 1;

    event SeatClaimed(uint256 indexed seatId, address indexed claimer);

    constructor(
        string memory name_,
        string memory symbol_,
        address _paymentToken,
        uint256 _price,
        uint256 _maxSupply,
        string memory baseURI_,
        address _owner
    ) ERC721(name_, symbol_) Ownable(_owner) {
        paymentToken = IERC20(_paymentToken);
        price = _price;
        maxSupply = _maxSupply;
        _baseTokenURI = baseURI_;
    }

    function _baseURI() internal view override returns (string memory) {
        return _baseTokenURI;
    }

    function setBaseURI(string memory baseURI_) external onlyOwner {
        _baseTokenURI = baseURI_;
    }

    function totalSupply() external view returns (uint256) {
        return _nextTokenId - 1;
    }

    function preMint(uint256 quantity) external onlyOwner {
        require(_nextTokenId - 1 + quantity <= maxSupply, "Exceeds max supply");
        for (uint256 i = 0; i < quantity; i++) {
            _mint(address(this), _nextTokenId);
            _nextTokenId++;
        }
    }

    function claim(uint256 seatId) external {
        require(ownerOf(seatId) == address(this), "Seat not available");
        require(paymentToken.transferFrom(msg.sender, owner(), price), "Payment failed");
        this.safeTransferFrom(address(this), msg.sender, seatId);
        emit SeatClaimed(seatId, msg.sender);
    }

    function isSeatAvailable(uint256 seatId) external view returns (bool) {
        if (seatId < 1 || seatId >= _nextTokenId) {
            return false;
        }
        return _ownerOf(seatId) == address(this);
    }

    function getSeatStatuses(uint256 from, uint256 to) external view returns (bool[] memory) {
        require(from >= 1 && from <= to, "Invalid range");
        uint256 len = to - from + 1;
        bool[] memory statuses = new bool[](len);
        for (uint256 i = 0; i < len; i++) {
            uint256 seatId = from + i;
            statuses[i] = seatId < _nextTokenId && _ownerOf(seatId) == address(this);
        }
        return statuses;
    }

    function onERC721Received(address, address, uint256, bytes calldata) external pure override returns (bytes4) {
        return IERC721Receiver.onERC721Received.selector;
    }
}
